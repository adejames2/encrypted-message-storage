# Encrypted Message Storage

A secure and decentralized encrypted messaging system built on the Stacks blockchain using Clarity smart contracts for private communication and secure file sharing.

## Overview

The Encrypted Message Storage system provides end-to-end encrypted messaging and file sharing capabilities while maintaining complete privacy and security. Users can send encrypted messages and share files securely without exposing sensitive data on-chain.

## Architecture

### 1. Private Messaging (`private-messaging.clar`)
- End-to-end encrypted messaging
- Message encryption and decryption
- Contact management system
- Message history and threading
- Privacy-preserving delivery

### 2. Secure File Sharing (`secure-file-haring.clar`)
- Encrypted file storage and sharing
- Access control and permissions
- File integrity verification
- Secure download mechanisms
- Storage optimization

## Key Features

- **End-to-End Encryption**: Messages encrypted before blockchain storage
- **Private Communication**: Zero-knowledge message delivery
- **Secure File Sharing**: Encrypted file storage with access controls
- **Contact Management**: Encrypted address book functionality
- **Message Threading**: Conversation organization and history
- **File Integrity**: Cryptographic verification of shared files

## Smart Contracts

| Contract | Description | Primary Functions |
|----------|-------------|-------------------|
| `private-messaging` | Core messaging and encryption | `send-message`, `get-messages`, `manage-contacts` |
| `secure-file-haring` | File storage and sharing | `upload-file`, `share-file`, `download-file` |

## Development Setup

1. **Prerequisites**:
   - [Clarinet](https://docs.hiro.so/clarinet) installed
   - Node.js and npm
   - Git

2. **Installation**:
   ```bash
   git clone https://github.com/adejames2/encrypted-message-storage.git
   cd encrypted-message-storage
   npm install
   ```

3. **Testing**:
   ```bash
   clarinet check
   clarinet test
   ```

## Usage

### Private Messaging
- Send encrypted messages to other users
- Manage contact lists securely
- Organize conversations by thread
- Access message history

### File Sharing
- Upload encrypted files to secure storage
- Share files with specific users or groups
- Control access permissions
- Verify file integrity before download

## Security

- AES-256 encryption for message content
- RSA key exchange for secure communication
- Hash-based file integrity verification
- Access control lists for shared resources

## License

This project is licensed under the MIT License.
