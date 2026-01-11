;; Legal Entity Identifier (LEI) Registry Smart Contract
;; A decentralized registry system for managing Legal Entity Identifiers with comprehensive
;; lifecycle management, ownership controls, administrative hierarchies, and regulatory compliance features.
;; Provides immutable audit trails, automated expiration handling, and multi-tier access control.

;; Access control and authorization error codes
(define-constant ERR-UNAUTHORIZED-ACCESS (err u100))
(define-constant ERR-INSUFFICIENT-PERMISSIONS (err u101))
(define-constant ERR-ADMIN-PRIVILEGES-REQUIRED (err u102))
(define-constant ERR-INVALID-ADMINISTRATOR (err u103))

;; Data validation error codes
(define-constant ERR-MALFORMED-LEI-FORMAT (err u200))
(define-constant ERR-INVALID-LIFECYCLE-STATUS (err u201))
(define-constant ERR-INVALID-EXPIRATION-DATE (err u202))
(define-constant ERR-INVALID-PRINCIPAL-ADDRESS (err u203))

;; Business logic and state management error codes
(define-constant ERR-DUPLICATE-LEI-EXISTS (err u300))
(define-constant ERR-LEI-RECORD-NOT-FOUND (err u301))
(define-constant ERR-LEI-HAS-EXPIRED (err u302))
(define-constant ERR-IDENTICAL-OWNER-TRANSFER (err u303))

;; Status constants for entity lifecycle management
(define-constant status-active "ACTIVE")
(define-constant status-suspended "SUSPENDED")
(define-constant status-expired "EXPIRED")
(define-constant status-retired "RETIRED")

;; Administrative permission level constants
(define-constant admin-tier-super "SUPER")
(define-constant admin-tier-basic "BASIC")
(define-constant admin-tier-none "NONE")

;; System constraint constants
(define-constant max-entities-per-owner u50)
(define-constant lei-code-length u20)
(define-constant max-batch-size u20)

;; Core storage map for all LEI records with ownership and lifecycle metadata
(define-map lei-records
  { lei-code: (string-ascii 20) }
  {
    owner: principal,
    status: (string-ascii 12),
    registered-at-height: uint,
    expires-at-height: uint,
    modified-at-height: uint
  }
)

;; Index mapping owner addresses to their collection of LEI codes
(define-map owner-lei-index
  { owner-address: principal }
  { 
    count: uint,
    lei-codes: (list 50 (string-ascii 20))
  }
)

;; Registry of administrators with their access privileges and authorization levels
(define-map admin-registry
  { admin-address: principal }
  { 
    is-active: bool,
    tier: (string-ascii 10)
  }
)

;; Global state variables for contract governance and statistics
(define-data-var contract-owner principal tx-sender)
(define-data-var total-leis-registered uint u0)

;; Validates that the LEI code meets the required 20-character format specification
(define-private (is-valid-lei-format (lei-code (string-ascii 20)))
  (is-eq (len lei-code) lei-code-length)
)

;; Checks if the provided status value matches one of the defined lifecycle states
(define-private (is-valid-status (status-string (string-ascii 12)))
  (or 
    (is-eq status-string status-active)
    (is-eq status-string status-suspended)
    (is-eq status-string status-expired)
    (is-eq status-string status-retired)
  )
)

;; Verifies that a principal address conforms to Stacks protocol standards
(define-private (is-valid-principal (principal-addr principal))
  (is-standard principal-addr)
)

;; Determines if the transaction sender possesses basic administrative rights
(define-private (has-basic-admin-access)
  (let ((admin-data (map-get? admin-registry { admin-address: tx-sender })))
    (or
      (is-eq tx-sender (var-get contract-owner))
      (and 
        (is-some admin-data)
        (get is-active (unwrap-panic admin-data))
      )
    )
  )
)

;; Determines if the transaction sender possesses elevated super-admin privileges
(define-private (has-super-admin-access)
  (let ((admin-data (map-get? admin-registry { admin-address: tx-sender })))
    (or
      (is-eq tx-sender (var-get contract-owner))
      (and 
        (is-some admin-data)
        (get is-active (unwrap-panic admin-data))
        (is-eq (get tier (unwrap-panic admin-data)) admin-tier-super)
      )
    )
  )
)

;; Checks if the caller has authorization to modify the specified LEI record
(define-private (can-modify-lei (lei-code (string-ascii 20)))
  (let ((lei-data (map-get? lei-records { lei-code: lei-code })))
    (if (is-some lei-data)
      (let ((record (unwrap-panic lei-data)))
        (or 
          (has-basic-admin-access)
          (is-eq tx-sender (get owner record))
        )
      )
      false
    )
  )
)

;; Appends an LEI code to the owner's indexed collection
(define-private (append-lei-to-owner (lei-code (string-ascii 20)) (owner-addr principal))
  (let (
    (current-data (default-to 
      { count: u0, lei-codes: (list) }
      (map-get? owner-lei-index { owner-address: owner-addr })
    ))
  )
    (let (
      (current-list (get lei-codes current-data))
      (current-count (get count current-data))
    )
      (match (as-max-len? (append current-list lei-code) u50)
        updated-list (begin
          (map-set owner-lei-index
            { owner-address: owner-addr }
            { 
              count: (+ current-count u1),
              lei-codes: updated-list
            }
          )
          true
        )
        false
      )
    )
  )
)

;; Removes an LEI code from the owner's indexed collection
(define-private (remove-lei-from-owner (lei-code (string-ascii 20)) (owner-addr principal))
  (let ((current-data (map-get? owner-lei-index { owner-address: owner-addr })))
    (if (is-some current-data)
      (let (
        (data (unwrap-panic current-data))
        (current-list (get lei-codes data))
        (current-count (get count data))
      )
        (let ((filter-result (fold filter-lei-code current-list 
          { target: lei-code, result: (list) }
        )))
          (map-set owner-lei-index
            { owner-address: owner-addr }
            { 
              count: (- current-count u1),
              lei-codes: (get result filter-result)
            }
          )
          true
        )
      )
      true
    )
  )
)

;; Iterator function that filters out a specific LEI code from a list
(define-private (filter-lei-code
  (current-lei (string-ascii 20))
  (acc { target: (string-ascii 20), result: (list 50 (string-ascii 20)) })
)
  (let (
    (target-lei (get target acc))
    (result-list (get result acc))
  )
    (if (is-eq current-lei target-lei)
      acc
      { 
        target: target-lei,
        result: (default-to result-list 
          (as-max-len? (append result-list current-lei) u50)
        )
      }
    )
  )
)

;; Transfers ownership of the entire contract to a new administrator
(define-public (transfer-contract-ownership (new-owner principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (is-valid-principal new-owner) ERR-INVALID-PRINCIPAL-ADDRESS)
    (asserts! (not (is-eq new-owner tx-sender)) ERR-IDENTICAL-OWNER-TRANSFER)
    (ok (var-set contract-owner new-owner))
  )
)

;; Grants administrative access to a principal with specified tier level
(define-public (add-administrator (new-admin principal) (tier-level (string-ascii 10)))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (is-valid-principal new-admin) ERR-INVALID-PRINCIPAL-ADDRESS)
    (asserts! 
      (or (is-eq tier-level admin-tier-super) (is-eq tier-level admin-tier-basic))
      ERR-INVALID-ADMINISTRATOR
    )
    (asserts! (not (is-eq new-admin tx-sender)) ERR-IDENTICAL-OWNER-TRANSFER)
    (ok (map-set admin-registry 
      { admin-address: new-admin }
      { is-active: true, tier: tier-level }
    ))
  )
)

;; Revokes administrative privileges from a specified principal
(define-public (remove-administrator (admin-to-remove principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (is-valid-principal admin-to-remove) ERR-INVALID-PRINCIPAL-ADDRESS)
    (asserts! (not (is-eq admin-to-remove tx-sender)) ERR-IDENTICAL-OWNER-TRANSFER)
    (ok (map-set admin-registry 
      { admin-address: admin-to-remove }
      { is-active: false, tier: admin-tier-none }
    ))
  )
)

;; Creates a new LEI record with specified owner and expiration parameters
(define-public (create-lei-record
  (lei-code (string-ascii 20))
  (lei-owner principal)
  (expiration-height uint)
)
  (begin
    (asserts! (has-basic-admin-access) ERR-ADMIN-PRIVILEGES-REQUIRED)
    (asserts! (is-valid-lei-format lei-code) ERR-MALFORMED-LEI-FORMAT)
    (asserts! (is-valid-principal lei-owner) ERR-INVALID-PRINCIPAL-ADDRESS)
    (asserts! (> expiration-height block-height) ERR-INVALID-EXPIRATION-DATE)
    (asserts! 
      (is-none (map-get? lei-records { lei-code: lei-code }))
      ERR-DUPLICATE-LEI-EXISTS
    )
    
    (map-set lei-records
      { lei-code: lei-code }
      {
        owner: lei-owner,
        status: status-active,
        registered-at-height: block-height,
        expires-at-height: expiration-height,
        modified-at-height: block-height
      }
    )
    
    (asserts! 
      (append-lei-to-owner lei-code lei-owner)
      ERR-INVALID-PRINCIPAL-ADDRESS
    )
    
    (var-set total-leis-registered (+ (var-get total-leis-registered) u1))
    
    (print {
      event: "lei-registered",
      lei: lei-code,
      owner: lei-owner,
      height: block-height
    })
    
    (ok true)
  )
)

;; Transfers ownership of an LEI record to a different principal
(define-public (change-lei-owner (lei-code (string-ascii 20)) (new-owner principal))
  (begin
    (asserts! (is-valid-lei-format lei-code) ERR-MALFORMED-LEI-FORMAT)
    (asserts! (is-valid-principal new-owner) ERR-INVALID-PRINCIPAL-ADDRESS)
    (asserts! (can-modify-lei lei-code) ERR-INSUFFICIENT-PERMISSIONS)
    
    (let ((lei-data (unwrap! (map-get? lei-records { lei-code: lei-code }) ERR-LEI-RECORD-NOT-FOUND)))
      (let ((previous-owner (get owner lei-data)))
        (asserts! (not (is-eq previous-owner new-owner)) ERR-IDENTICAL-OWNER-TRANSFER)
        
        (map-set lei-records
          { lei-code: lei-code }
          (merge lei-data { 
            owner: new-owner,
            modified-at-height: block-height
          })
        )
        
        (asserts! (remove-lei-from-owner lei-code previous-owner) ERR-INVALID-PRINCIPAL-ADDRESS)
        (asserts! (append-lei-to-owner lei-code new-owner) ERR-INVALID-PRINCIPAL-ADDRESS)
        
        (print {
          event: "lei-ownership-changed",
          lei: lei-code,
          from: previous-owner,
          to: new-owner,
          height: block-height
        })
        
        (ok true)
      )
    )
  )
)

;; Updates the lifecycle status of an LEI record
(define-public (set-lei-status (lei-code (string-ascii 20)) (new-status (string-ascii 12)))
  (begin
    (asserts! (has-basic-admin-access) ERR-ADMIN-PRIVILEGES-REQUIRED)
    (asserts! (is-valid-lei-format lei-code) ERR-MALFORMED-LEI-FORMAT)
    (asserts! (is-valid-status new-status) ERR-INVALID-LIFECYCLE-STATUS)
    
    (let ((lei-data (unwrap! (map-get? lei-records { lei-code: lei-code }) ERR-LEI-RECORD-NOT-FOUND)))
      (map-set lei-records
        { lei-code: lei-code }
        (merge lei-data { 
          status: new-status,
          modified-at-height: block-height
        })
      )
      
      (print {
        event: "lei-status-updated",
        lei: lei-code,
        status: new-status,
        height: block-height
      })
      
      (ok true)
    )
  )
)

;; Renews an LEI record by extending its expiration date
(define-public (renew-lei (lei-code (string-ascii 20)) (new-expiration uint))
  (begin
    (asserts! (has-basic-admin-access) ERR-ADMIN-PRIVILEGES-REQUIRED)
    (asserts! (is-valid-lei-format lei-code) ERR-MALFORMED-LEI-FORMAT)
    (asserts! (> new-expiration block-height) ERR-INVALID-EXPIRATION-DATE)
    
    (let ((lei-data (unwrap! (map-get? lei-records { lei-code: lei-code }) ERR-LEI-RECORD-NOT-FOUND)))
      (map-set lei-records
        { lei-code: lei-code }
        (merge lei-data { 
          expires-at-height: new-expiration,
          status: status-active,
          modified-at-height: block-height
        })
      )
      
      (print {
        event: "lei-renewed",
        lei: lei-code,
        new-expiration: new-expiration,
        height: block-height
      })
      
      (ok true)
    )
  )
)

;; Processes multiple LEI expirations in a single batch transaction
(define-public (expire-leis-batch (lei-list (list 20 (string-ascii 20))))
  (begin
    (asserts! (has-super-admin-access) ERR-UNAUTHORIZED-ACCESS)
    (ok (map expire-single-lei lei-list))
  )
)

;; Marks a single LEI as expired if it has passed its expiration date
(define-private (expire-single-lei (lei-code (string-ascii 20)))
  (let ((lei-data (map-get? lei-records { lei-code: lei-code })))
    (if (is-some lei-data)
      (let ((record (unwrap-panic lei-data)))
        (if (and 
          (< (get expires-at-height record) block-height)
          (is-eq (get status record) status-active)
        )
          (map-set lei-records
            { lei-code: lei-code }
            (merge record { 
              status: status-expired,
              modified-at-height: block-height
            })
          )
          false
        )
      )
      false
    )
  )
)

;; Retrieves the complete record information for a specific LEI
(define-read-only (get-lei-details (lei-code (string-ascii 20)))
  (ok (map-get? lei-records { lei-code: lei-code }))
)

;; Checks whether an LEI is currently valid and not expired
(define-read-only (is-lei-valid (lei-code (string-ascii 20)))
  (let ((lei-data (map-get? lei-records { lei-code: lei-code })))
    (if (is-some lei-data)
      (let ((record (unwrap-panic lei-data)))
        (ok (and 
          (is-eq (get status record) status-active)
          (> (get expires-at-height record) block-height)
        ))
      )
      ERR-LEI-RECORD-NOT-FOUND
    )
  )
)

;; Retrieves all LEI codes owned by a specific principal
(define-read-only (get-owner-leis (owner-addr principal))
  (ok (default-to 
    { count: u0, lei-codes: (list) }
    (map-get? owner-lei-index { owner-address: owner-addr })
  ))
)

;; Retrieves global statistics about the LEI registry
(define-read-only (get-registry-stats)
  (ok {
    total-leis: (var-get total-leis-registered),
    contract-owner: (var-get contract-owner),
    current-height: block-height
  })
)

;; Retrieves administrative information for a specified principal
(define-read-only (get-admin-info (principal-addr principal))
  (let ((admin-data (map-get? admin-registry { admin-address: principal-addr })))
    (ok {
      is-contract-owner: (is-eq principal-addr (var-get contract-owner)),
      has-admin-access: (and 
        (is-some admin-data)
        (get is-active (unwrap-panic admin-data))
      ),
      admin-tier: (if (is-some admin-data)
        (get tier (unwrap-panic admin-data))
        admin-tier-none
      )
    })
  )
)

;; Validates the format of an LEI code
(define-read-only (validate-lei-format (lei-code (string-ascii 20)))
  (ok (is-valid-lei-format lei-code))
)

;; Initialize contract deployer with super-administrator privileges
(map-set admin-registry 
  { admin-address: tx-sender }
  { is-active: true, tier: admin-tier-super }
)