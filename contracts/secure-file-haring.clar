
;; title: secure-file-haring
;; version:
;; summary:
;; description:

;; Secure File Sharing Smart Contract
;; Encrypted file storage and sharing with access controls

;; Constants
(define-constant ERR_UNAUTHORIZED (err u401))
(define-constant ERR_FILE_NOT_FOUND (err u404))
(define-constant ERR_INVALID_FILE_SIZE (err u400))
(define-constant ERR_ACCESS_DENIED (err u403))
(define-constant ERR_FILE_EXISTS (err u405))
(define-constant ERR_INSUFFICIENT_STORAGE (err u406))
(define-constant ERR_INVALID_PERMISSIONS (err u407))

;; Contract owner
(define-constant CONTRACT_OWNER tx-sender)

;; System parameters
(define-constant MAX_FILE_SIZE u10485760) ;; 10MB
(define-constant MAX_FILENAME_SIZE u256)
(define-constant STORAGE_FEE_PER_MB u100000)
(define-constant MAX_SHARE_RECIPIENTS u100)

;; Data Variables
(define-data-var total-files uint u0)
(define-data-var total-storage-used uint u0)
(define-data-var storage-fee uint STORAGE_FEE_PER_MB)
(define-data-var is-paused bool false)
(define-data-var admin principal CONTRACT_OWNER)

;; Data Maps
(define-map files uint {
    owner: principal,
    filename: (string-ascii 256),
    file-hash: (buff 32),
    encrypted-content: (buff 4096),
    file-size: uint,
    upload-time: uint,
    access-type: (string-ascii 10), ;; "private", "shared", "public"
    download-count: uint,
    is-active: bool
})

(define-map file-permissions { file-id: uint, user: principal } {
    permission-type: (string-ascii 10), ;; "read", "write", "admin"
    granted-by: principal,
    granted-at: uint,
    expires-at: (optional uint),
    is-revoked: bool
})

(define-map user-storage principal {
    total-files: uint,
    storage-used: uint,
    storage-limit: uint,
    files-shared: uint,
    files-received: uint
})

(define-map file-shares uint {
    shared-with: (list 100 principal),
    share-message: (buff 512),
    share-key: (buff 64),
    created-at: uint,
    expires-at: (optional uint),
    download-limit: (optional uint)
})

(define-map file-metadata uint {
    content-type: (string-ascii 50),
    encryption-method: (string-ascii 20),
    checksum: (buff 32),
    compression: (string-ascii 20),
    version: uint
})

(define-map download-history { file-id: uint, downloader: principal } {
    download-time: uint,
    download-ip: (optional (buff 16)),
    user-agent: (optional (string-ascii 256)),
    verified: bool
})

;; Counters
(define-data-var file-counter uint u0)
(define-data-var share-counter uint u0)

;; Read-only functions

;; Get file information
(define-read-only (get-file-info (file-id uint))
    (map-get? files file-id)
)

;; Get file permissions
(define-read-only (get-file-permissions (file-id uint) (user principal))
    (map-get? file-permissions { file-id: file-id, user: user })
)

;; Get user storage info
(define-read-only (get-user-storage (user principal))
    (map-get? user-storage user)
)

;; Get file share info
(define-read-only (get-file-share (file-id uint))
    (map-get? file-shares file-id)
)

;; Get file metadata
(define-read-only (get-file-metadata (file-id uint))
    (map-get? file-metadata file-id)
)

;; Get download history
(define-read-only (get-download-history (file-id uint) (downloader principal))
    (map-get? download-history { file-id: file-id, downloader: downloader })
)

;; Get total files count
(define-read-only (get-total-files)
    (var-get file-counter)
)

;; Get storage fee
(define-read-only (get-storage-fee)
    (var-get storage-fee)
)

;; Check file access
(define-read-only (can-access-file (file-id uint) (user principal))
    (match (get-file-info file-id)
        file-info
            (let (
                (owner (get owner file-info))
                (access-type (get access-type file-info))
            )
                (or 
                    (is-eq user owner)
                    (is-eq access-type "public")
                    (and 
                        (is-eq access-type "shared")
                        (is-some (get-file-permissions file-id user))
                    )
                )
            )
        false
    )
)

;; Private functions

;; Check if caller is admin
(define-private (is-admin (caller principal))
    (is-eq caller (var-get admin))
)

;; Increment file counter
(define-private (increment-file-counter)
    (let (
        (current (var-get file-counter))
        (new-counter (+ current u1))
    )
        (var-set file-counter new-counter)
        new-counter
    )
)

;; Calculate storage cost
(define-private (calculate-storage-cost (file-size uint))
    (let (
        (size-in-mb (/ (+ file-size u1048575) u1048576)) ;; Round up to MB
    )
        (* size-in-mb (var-get storage-fee))
    )
)

;; Update user storage stats
(define-private (update-user-storage (user principal) (file-size uint) (increment bool))
    (let (
        (current-storage (default-to 
            { total-files: u0, storage-used: u0, storage-limit: u104857600, files-shared: u0, files-received: u0 }
            (get-user-storage user)
        ))
        (new-files (if increment 
            (+ (get total-files current-storage) u1)
            (- (get total-files current-storage) u1)
        ))
        (new-storage (if increment 
            (+ (get storage-used current-storage) file-size)
            (- (get storage-used current-storage) file-size)
        ))
    )
        (map-set user-storage user
            (merge current-storage 
                { 
                    total-files: new-files,
                    storage-used: new-storage
                }
            )
        )
    )
)

;; Public functions

;; Upload encrypted file
(define-public (upload-file 
    (filename (string-ascii 256))
    (file-hash (buff 32))
    (encrypted-content (buff 4096))
    (file-size uint)
    (content-type (string-ascii 50))
    (encryption-method (string-ascii 20))
    (access-type (string-ascii 10))
)
    (begin
        (asserts! (not (var-get is-paused)) ERR_UNAUTHORIZED)
        (asserts! (<= file-size MAX_FILE_SIZE) ERR_INVALID_FILE_SIZE)
        (asserts! (<= (len filename) MAX_FILENAME_SIZE) ERR_INVALID_FILE_SIZE)
        
        (let (
            (storage-cost (calculate-storage-cost file-size))
            (file-id (increment-file-counter))
        )
            ;; Pay storage fee
            (match (stx-transfer? storage-cost tx-sender (as-contract tx-sender))
                success
                    (begin
                        ;; Store file information
                        (map-set files file-id {
                            owner: tx-sender,
                            filename: filename,
                            file-hash: file-hash,
                            encrypted-content: encrypted-content,
                            file-size: file-size,
                            upload-time: block-height,
                            access-type: access-type,
                            download-count: u0,
                            is-active: true
                        })
                        
                        ;; Store file metadata
                        (map-set file-metadata file-id {
                            content-type: content-type,
                            encryption-method: encryption-method,
                            checksum: file-hash,
                            compression: "none",
                            version: u1
                        })
                        
                        ;; Update storage stats
                        (update-user-storage tx-sender file-size true)
                        (var-set total-files (+ (var-get total-files) u1))
                        (var-set total-storage-used (+ (var-get total-storage-used) file-size))
                        
                        (ok file-id)
                    )
                error ERR_INSUFFICIENT_STORAGE
            )
        )
    )
)

;; Share file with users
(define-public (share-file 
    (file-id uint)
    (recipients (list 100 principal))
    (permission-type (string-ascii 10))
    (share-message (buff 512))
    (expires-at (optional uint))
)
    (begin
        (asserts! (not (var-get is-paused)) ERR_UNAUTHORIZED)
        
        (match (get-file-info file-id)
            file-info
                (begin
                    (asserts! (is-eq tx-sender (get owner file-info)) ERR_UNAUTHORIZED)
                    (asserts! (get is-active file-info) ERR_FILE_NOT_FOUND)
                    
                    ;; Create file share
                    (map-set file-shares file-id {
                        shared-with: recipients,
                        share-message: share-message,
                        share-key: (sha256 (concat (unwrap-panic (to-consensus-buff? file-id)) (unwrap-panic (to-consensus-buff? block-height)))),
                        created-at: block-height,
                        expires-at: expires-at,
                        download-limit: none
                    })
                    
                    ;; Grant permissions to recipients
                    (let (
                        (permission-grants (map grant-file-permission recipients))
                    )
                        (ok true)
                    )
                )
            ERR_FILE_NOT_FOUND
        )
    )
)

;; Grant file permission to user
(define-private (grant-file-permission (user principal))
    (map-set file-permissions { file-id: u0, user: user } {
        permission-type: "read",
        granted-by: tx-sender,
        granted-at: block-height,
        expires-at: none,
        is-revoked: false
    })
)

;; Download file (increment download count)
(define-public (download-file (file-id uint))
    (begin
        (asserts! (not (var-get is-paused)) ERR_UNAUTHORIZED)
        (asserts! (can-access-file file-id tx-sender) ERR_ACCESS_DENIED)
        
        (match (get-file-info file-id)
            file-info
                (begin
                    (asserts! (get is-active file-info) ERR_FILE_NOT_FOUND)
                    
                    ;; Update download count
                    (map-set files file-id
                        (merge file-info 
                            { download-count: (+ (get download-count file-info) u1) }
                        )
                    )
                    
                    ;; Record download history
                    (map-set download-history { file-id: file-id, downloader: tx-sender } {
                        download-time: block-height,
                        download-ip: none,
                        user-agent: none,
                        verified: true
                    })
                    
                    (ok (get encrypted-content file-info))
                )
            ERR_FILE_NOT_FOUND
        )
    )
)

;; Delete file
(define-public (delete-file (file-id uint))
    (begin
        (asserts! (not (var-get is-paused)) ERR_UNAUTHORIZED)
        
        (match (get-file-info file-id)
            file-info
                (begin
                    (asserts! (is-eq tx-sender (get owner file-info)) ERR_UNAUTHORIZED)
                    
                    ;; Mark file as inactive
                    (map-set files file-id
                        (merge file-info { is-active: false })
                    )
                    
                    ;; Update storage stats
                    (update-user-storage tx-sender (get file-size file-info) false)
                    (var-set total-storage-used (- (var-get total-storage-used) (get file-size file-info)))
                    
                    (ok true)
                )
            ERR_FILE_NOT_FOUND
        )
    )
)

;; Revoke file permission
(define-public (revoke-file-permission (file-id uint) (user principal))
    (begin
        (asserts! (not (var-get is-paused)) ERR_UNAUTHORIZED)
        
        (match (get-file-info file-id)
            file-info
                (begin
                    (asserts! (is-eq tx-sender (get owner file-info)) ERR_UNAUTHORIZED)
                    
                    (match (get-file-permissions file-id user)
                        permission-data
                            (begin
                                (map-set file-permissions { file-id: file-id, user: user }
                                    (merge permission-data { is-revoked: true })
                                )
                                (ok true)
                            )
                        ERR_ACCESS_DENIED
                    )
                )
            ERR_FILE_NOT_FOUND
        )
    )
)

;; Set storage fee (admin only)
(define-public (set-storage-fee (new-fee uint))
    (begin
        (asserts! (is-admin tx-sender) ERR_UNAUTHORIZED)
        (var-set storage-fee new-fee)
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

