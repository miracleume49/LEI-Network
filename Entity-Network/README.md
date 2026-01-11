# Legal Entity Identifier (LEI) Registry Smart Contract

## Overview

This smart contract implements a decentralized registry system for managing Legal Entity Identifiers with comprehensive lifecycle management, ownership controls, administrative hierarchies, and regulatory compliance features. The system provides immutable audit trails, automated expiration handling, and multi-tier access control.

## Features

- **Decentralized LEI Management**: Create, transfer, and manage Legal Entity Identifiers on-chain
- **Multi-Tier Access Control**: Super-admin and basic admin privilege levels
- **Lifecycle Management**: Track LEI status through active, suspended, expired, and retired states
- **Ownership Tracking**: Indexed mapping of LEI codes to owner addresses
- **Automated Expiration**: Batch processing capabilities for expired LEIs
- **Immutable Audit Trail**: All modifications are recorded with block heights and events
- **Regulatory Compliance**: Built-in validation and expiration date enforcement

## Architecture

### Data Structures

**LEI Records Map**
Stores core LEI information including owner, status, registration height, expiration height, and modification timestamp.

**Owner-LEI Index**
Maintains a reverse index mapping principals to their collection of LEI codes (maximum 50 per owner).

**Admin Registry**
Tracks administrator addresses with their active status and tier level.

### Constants

**Status Values**
- ACTIVE: Currently valid and operational
- SUSPENDED: Temporarily inactive
- EXPIRED: Past expiration date
- RETIRED: Permanently deactivated

**Admin Tiers**
- SUPER: Full administrative privileges including batch operations
- BASIC: Standard administrative functions
- NONE: No administrative access

**System Constraints**
- Maximum entities per owner: 50
- LEI code length: 20 characters
- Maximum batch processing size: 20

## Error Codes

### Access Control (100-103)
- 100: Unauthorized access
- 101: Insufficient permissions
- 102: Admin privileges required
- 103: Invalid administrator

### Data Validation (200-203)
- 200: Malformed LEI format
- 201: Invalid lifecycle status
- 202: Invalid expiration date
- 203: Invalid principal address

### Business Logic (300-303)
- 300: Duplicate LEI exists
- 301: LEI record not found
- 302: LEI has expired
- 303: Identical owner transfer attempted

## Public Functions

### Administrative Functions

**transfer-contract-ownership**
```clarity
(transfer-contract-ownership (new-owner principal))
```
Transfers complete contract ownership to a new principal. Only callable by current contract owner.

**add-administrator**
```clarity
(add-administrator (new-admin principal) (tier-level (string-ascii 10)))
```
Grants administrative privileges with specified tier (SUPER or BASIC). Only callable by contract owner.

**remove-administrator**
```clarity
(remove-administrator (admin-to-remove principal))
```
Revokes administrative privileges. Only callable by contract owner.

### LEI Management Functions

**create-lei-record**
```clarity
(create-lei-record (lei-code (string-ascii 20)) (lei-owner principal) (expiration-height uint))
```
Creates a new LEI record. Requires basic admin access. LEI code must be exactly 20 characters and unique.

**change-lei-owner**
```clarity
(change-lei-owner (lei-code (string-ascii 20)) (new-owner principal))
```
Transfers LEI ownership. Callable by LEI owner or any administrator. Updates both LEI record and owner index.

**set-lei-status**
```clarity
(set-lei-status (lei-code (string-ascii 20)) (new-status (string-ascii 12)))
```
Updates LEI lifecycle status. Requires basic admin access. Status must be valid (ACTIVE, SUSPENDED, EXPIRED, or RETIRED).

**renew-lei**
```clarity
(renew-lei (lei-code (string-ascii 20)) (new-expiration uint))
```
Extends LEI expiration date and sets status to ACTIVE. Requires basic admin access.

**expire-leis-batch**
```clarity
(expire-leis-batch (lei-list (list 20 (string-ascii 20))))
```
Processes multiple LEI expirations in a single transaction. Requires super-admin access. Maximum 20 LEIs per batch.

## Read-Only Functions

**get-lei-details**
```clarity
(get-lei-details (lei-code (string-ascii 20)))
```
Retrieves complete record information for a specific LEI.

**is-lei-valid**
```clarity
(is-lei-valid (lei-code (string-ascii 20)))
```
Checks if an LEI is currently active and not expired.

**get-owner-leis**
```clarity
(get-owner-leis (owner-addr principal))
```
Returns all LEI codes owned by a specific principal.

**get-registry-stats**
```clarity
(get-registry-stats)
```
Retrieves global statistics including total LEIs registered, contract owner, and current block height.

**get-admin-info**
```clarity
(get-admin-info (principal-addr principal))
```
Returns administrative status and tier level for a principal.

**validate-lei-format**
```clarity
(validate-lei-format (lei-code (string-ascii 20)))
```
Validates that an LEI code meets the 20-character format requirement.

## Events

The contract emits the following events for audit trail purposes:

**lei-registered**
Emitted when a new LEI is created.

**lei-ownership-changed**
Emitted when LEI ownership is transferred.

**lei-status-updated**
Emitted when LEI status is modified.

**lei-renewed**
Emitted when an LEI expiration is extended.

## Security Considerations

- All administrative functions are protected by role-based access control
- LEI format validation prevents malformed identifiers
- Expiration date validation ensures future dates only
- Duplicate LEI prevention maintains registry integrity
- Owner transfer validation prevents accidental same-owner transfers
- Principal validation ensures address conformance to Stacks standards

## Initialization

Upon deployment, the contract automatically grants super-administrator privileges to the deploying address, establishing the initial contract owner with full administrative capabilities.

## Usage Examples

### Creating an LEI
```clarity
(contract-call? .lei-registry create-lei-record 
  "12345678901234567890" 
  'ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM 
  u1000000)
```

### Transferring Ownership
```clarity
(contract-call? .lei-registry change-lei-owner 
  "12345678901234567890" 
  'ST2CY5V39NHDPWSXMW9QDT3HC3GD6Q6XX4CFRK9AG)
```

### Checking Validity
```clarity
(contract-call? .lei-registry is-lei-valid "12345678901234567890")
```