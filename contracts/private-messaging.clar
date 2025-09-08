
;; title: private-messaging
;; version:
;; summary:
;; description:

;; Private Messaging Smart Contract
;; End-to-end encrypted messaging and contact management

;; Constants
(define-constant ERR_UNAUTHORIZED (err u401))
(define-constant ERR_MESSAGE_NOT_FOUND (err u404))
(define-constant ERR_INVALID_RECIPIENT (err u400))
(define-constant ERR_MESSAGE_TOO_LARGE (err u402))
(define-constant ERR_CONTACT_NOT_FOUND (err u403))
(define-constant ERR_ALREADY_EXISTS (err u405))
(define-constant ERR_INSUFFICIENT_BALANCE (err u406))

;; Contract owner
(define-constant CONTRACT_OWNER tx-sender)

;; System parameters
(define-constant MAX_MESSAGE_SIZE u2048)
(define-constant MAX_CONTACT_NAME_SIZE u64)
(define-constant MESSAGE_FEE u10000)
(define-constant MAX_THREAD_MESSAGES u1000)

;; Data Variables
(define-data-var total-messages uint u0)
(define-data-var total-users uint u0)
(define-data-var message-fee uint MESSAGE_FEE)
(define-data-var is-paused bool false)
(define-data-var admin principal CONTRACT_OWNER)

;; Data Maps
(define-map messages uint {
    sender: principal,
    recipient: principal,
    encrypted-content: (buff 2048),
    timestamp: uint,
    thread-id: uint,
    message-hash: (buff 32),
    is-read: bool,
    reply-to: (optional uint)
})

(define-map user-profiles principal {
    public-key: (buff 64),
    encrypted-name: (buff 128),
    total-sent: uint,
    total-received: uint,
    last-active: uint,
    is-active: bool
})

(define-map contacts { owner: principal, contact: principal } {
    encrypted-name: (buff 64),
    contact-key: (buff 64),
    added-at: uint,
    is-blocked: bool,
    trust-level: uint
})

(define-map message-threads uint {
    participants: (list 2 principal),
    thread-name: (buff 128),
    created-at: uint,
    last-message: uint,
    message-count: uint,
    is-archived: bool
})

(define-map user-message-box { user: principal, message-id: uint } {
    box-type: (string-ascii 10), ;; "inbox" or "sent"
    is-deleted: bool,
    folder: (string-ascii 20)
})

(define-map encryption-keys principal {
    public-key: (buff 64),
    key-hash: (buff 32),
    created-at: uint,
    expires-at: uint,
    is-revoked: bool
})

;; Counters
(define-data-var message-counter uint u0)
(define-data-var thread-counter uint u0)

;; Read-only functions

;; Get message by ID
(define-read-only (get-message (message-id uint))
    (map-get? messages message-id)
)

;; Get user profile
(define-read-only (get-user-profile (user principal))
    (map-get? user-profiles user)
)

;; Get contact information
(define-read-only (get-contact-info (owner principal) (contact principal))
    (map-get? contacts { owner: owner, contact: contact })
)

;; Get thread information
(define-read-only (get-thread-info (thread-id uint))
    (map-get? message-threads thread-id)
)

;; Get user message box entry
(define-read-only (get-message-box-entry (user principal) (message-id uint))
    (map-get? user-message-box { user: user, message-id: message-id })
)

;; Get encryption key
(define-read-only (get-encryption-key (user principal))
    (map-get? encryption-keys user)
)

;; Get total messages count
(define-read-only (get-total-messages)
    (var-get message-counter)
)

;; Get message fee
(define-read-only (get-message-fee)
    (var-get message-fee)
)

;; Check if user exists
(define-read-only (user-exists (user principal))
    (is-some (get-user-profile user))
)

;; Private functions

;; Check if caller is admin
(define-private (is-admin (caller principal))
    (is-eq caller (var-get admin))
)

;; Increment message counter
(define-private (increment-message-counter)
    (let (
        (current (var-get message-counter))
        (new-counter (+ current u1))
    )
        (var-set message-counter new-counter)
        new-counter
    )
)

;; Increment thread counter
(define-private (increment-thread-counter)
    (let (
        (current (var-get thread-counter))
        (new-counter (+ current u1))
    )
        (var-set thread-counter new-counter)
        new-counter
    )
)

;; Create or get thread for two users
(define-private (get-or-create-thread (user1 principal) (user2 principal))
    (let (
        (thread-id (increment-thread-counter))
        (participants (list user1 user2))
    )
        (map-set message-threads thread-id {
            participants: participants,
            thread-name: 0x,
            created-at: block-height,
            last-message: u0,
            message-count: u0,
            is-archived: false
        })
        thread-id
    )
)

;; Public functions

;; Register user profile
(define-public (register-user 
    (public-key (buff 64))
    (encrypted-name (buff 128))
)
    (begin
        (asserts! (not (var-get is-paused)) ERR_UNAUTHORIZED)
        (asserts! (not (user-exists tx-sender)) ERR_ALREADY_EXISTS)
        
        ;; Create user profile
        (map-set user-profiles tx-sender {
            public-key: public-key,
            encrypted-name: encrypted-name,
            total-sent: u0,
            total-received: u0,
            last-active: block-height,
            is-active: true
        })
        
        ;; Store encryption key
        (map-set encryption-keys tx-sender {
            public-key: public-key,
            key-hash: (sha256 public-key),
            created-at: block-height,
            expires-at: (+ block-height u52560), ;; ~1 year
            is-revoked: false
        })
        
        (var-set total-users (+ (var-get total-users) u1))
        (ok true)
    )
)

;; Send encrypted message
(define-public (send-message 
    (recipient principal)
    (encrypted-content (buff 2048))
    (message-hash (buff 32))
    (reply-to (optional uint))
)
    (begin
        (asserts! (not (var-get is-paused)) ERR_UNAUTHORIZED)
        (asserts! (user-exists tx-sender) ERR_UNAUTHORIZED)
        (asserts! (user-exists recipient) ERR_INVALID_RECIPIENT)
        (asserts! (<= (len encrypted-content) MAX_MESSAGE_SIZE) ERR_MESSAGE_TOO_LARGE)
        (asserts! (not (is-eq tx-sender recipient)) ERR_INVALID_RECIPIENT)
        
        ;; Pay message fee
        (match (stx-transfer? (var-get message-fee) tx-sender (as-contract tx-sender))
            success
                (let (
                    (message-id (increment-message-counter))
                    (thread-id (get-or-create-thread tx-sender recipient))
                )
                    ;; Store message
                    (map-set messages message-id {
                        sender: tx-sender,
                        recipient: recipient,
                        encrypted-content: encrypted-content,
                        timestamp: block-height,
                        thread-id: thread-id,
                        message-hash: message-hash,
                        is-read: false,
                        reply-to: reply-to
                    })
                    
                    ;; Update message boxes
                    (map-set user-message-box { user: tx-sender, message-id: message-id } {
                        box-type: "sent",
                        is-deleted: false,
                        folder: "sent"
                    })
                    
                    (map-set user-message-box { user: recipient, message-id: message-id } {
                        box-type: "inbox",
                        is-deleted: false,
                        folder: "inbox"
                    })
                    
                    ;; Update user stats
                    (match (get-user-profile tx-sender)
                        sender-profile
                            (map-set user-profiles tx-sender
                                (merge sender-profile 
                                    { 
                                        total-sent: (+ (get total-sent sender-profile) u1),
                                        last-active: block-height
                                    }
                                )
                            )
                        false
                    )
                    
                    (match (get-user-profile recipient)
                        recipient-profile
                            (map-set user-profiles recipient
                                (merge recipient-profile 
                                    { total-received: (+ (get total-received recipient-profile) u1) }
                                )
                            )
                        false
                    )
                    
                    ;; Update thread
                    (match (get-thread-info thread-id)
                        thread-info
                            (map-set message-threads thread-id
                                (merge thread-info 
                                    {
                                        last-message: message-id,
                                        message-count: (+ (get message-count thread-info) u1)
                                    }
                                )
                            )
                        false
                    )
                    
                    (var-set total-messages (+ (var-get total-messages) u1))
                    (ok message-id)
                )
            error ERR_INSUFFICIENT_BALANCE
        )
    )
)

;; Add contact
(define-public (add-contact 
    (contact principal)
    (encrypted-name (buff 64))
    (contact-key (buff 64))
    (trust-level uint)
)
    (begin
        (asserts! (not (var-get is-paused)) ERR_UNAUTHORIZED)
        (asserts! (user-exists tx-sender) ERR_UNAUTHORIZED)
        (asserts! (user-exists contact) ERR_INVALID_RECIPIENT)
        (asserts! (not (is-eq tx-sender contact)) ERR_INVALID_RECIPIENT)
        (asserts! (<= trust-level u100) ERR_INVALID_RECIPIENT)
        
        (map-set contacts { owner: tx-sender, contact: contact } {
            encrypted-name: encrypted-name,
            contact-key: contact-key,
            added-at: block-height,
            is-blocked: false,
            trust-level: trust-level
        })
        (ok true)
    )
)

;; Mark message as read
(define-public (mark-message-read (message-id uint))
    (begin
        (asserts! (not (var-get is-paused)) ERR_UNAUTHORIZED)
        
        (match (get-message message-id)
            message-data
                (begin
                    (asserts! (is-eq tx-sender (get recipient message-data)) ERR_UNAUTHORIZED)
                    
                    (map-set messages message-id
                        (merge message-data { is-read: true })
                    )
                    (ok true)
                )
            ERR_MESSAGE_NOT_FOUND
        )
    )
)

;; Block contact
(define-public (block-contact (contact principal))
    (begin
        (asserts! (not (var-get is-paused)) ERR_UNAUTHORIZED)
        
        (match (get-contact-info tx-sender contact)
            contact-data
                (begin
                    (map-set contacts { owner: tx-sender, contact: contact }
                        (merge contact-data { is-blocked: true })
                    )
                    (ok true)
                )
            ERR_CONTACT_NOT_FOUND
        )
    )
)

;; Update user activity
(define-public (update-last-active)
    (begin
        (asserts! (user-exists tx-sender) ERR_UNAUTHORIZED)
        
        (match (get-user-profile tx-sender)
            profile-data
                (begin
                    (map-set user-profiles tx-sender
                        (merge profile-data { last-active: block-height })
                    )
                    (ok true)
                )
            ERR_UNAUTHORIZED
        )
    )
)

;; Set message fee (admin only)
(define-public (set-message-fee (new-fee uint))
    (begin
        (asserts! (is-admin tx-sender) ERR_UNAUTHORIZED)
        (var-set message-fee new-fee)
        (ok true)
    )
)

;; Pause contract (admin only)
(define-public (pause-contract)
    (begin
        (asserts! (is-admin tx-sender) ERR_UNAUTHORIZED)
        (var-set is-paused true)
        (ok true)
    )
)

;; Resume contract (admin only)
(define-public (resume-contract)
    (begin
        (asserts! (is-admin tx-sender) ERR_UNAUTHORIZED)
        (var-set is-paused false)
        (ok true)
    )
)

;; Transfer admin (admin only)
(define-public (transfer-admin (new-admin principal))
    (begin
        (asserts! (is-admin tx-sender) ERR_UNAUTHORIZED)
        (var-set admin new-admin)
        (ok true)
    )
)

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

