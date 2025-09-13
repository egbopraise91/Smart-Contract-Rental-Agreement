(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_AGREEMENT_NOT_FOUND (err u101))
(define-constant ERR_CLAIM_NOT_FOUND (err u118))
(define-constant ERR_INVALID_AMOUNT (err u119))
(define-constant ERR_CLAIM_ALREADY_RESOLVED (err u120))
(define-constant ERR_INSUFFICIENT_ESCROW (err u121))
(define-constant ERR_DISPUTE_PERIOD_EXPIRED (err u122))

(define-data-var claim-counter uint u0)

(define-map insurance-claims
  uint
  {
    agreement-id: uint,
    claimant: principal,
    claim-type: (string-ascii 30),
    damage-description: (string-ascii 150),
    claim-amount: uint,
    evidence-hash: (string-ascii 64),
    status: (string-ascii 20),
    filed-at: uint,
    dispute-deadline: uint,
    resolved-at: uint,
    approved-amount: uint
  }
)

(define-map claim-disputes
  uint
  {
    disputed-by: principal,
    dispute-reason: (string-ascii 100),
    disputed-at: uint,
    resolved: bool
  }
)

(define-map claim-escrow
  uint
  {
    deposited-amount: uint,
    depositor: principal,
    released: bool
  }
)

(define-public (file-insurance-claim 
  (agreement-id uint) 
  (claim-type (string-ascii 30)) 
  (damage-description (string-ascii 150)) 
  (claim-amount uint) 
  (evidence-hash (string-ascii 64)))
  (let 
    (
      (agreement (unwrap! (contract-call? .Smart-Contract-Rental-Agreement get-agreement agreement-id) ERR_AGREEMENT_NOT_FOUND))
      (claim-id (+ (var-get claim-counter) u1))
      (dispute-deadline (+ stacks-block-height u2016))
    )
    (asserts! (is-eq tx-sender (get landlord agreement)) ERR_UNAUTHORIZED)
    (asserts! (> claim-amount u0) ERR_INVALID_AMOUNT)
    
    (map-set insurance-claims claim-id
      {
        agreement-id: agreement-id,
        claimant: tx-sender,
        claim-type: claim-type,
        damage-description: damage-description,
        claim-amount: claim-amount,
        evidence-hash: evidence-hash,
        status: "pending",
        filed-at: stacks-block-height,
        dispute-deadline: dispute-deadline,
        resolved-at: u0,
        approved-amount: u0
      }
    )
    
    (var-set claim-counter claim-id)
    (ok claim-id)
  )
)

(define-public (dispute-claim (claim-id uint) (dispute-reason (string-ascii 100)))
  (let 
    (
      (claim (unwrap! (map-get? insurance-claims claim-id) ERR_CLAIM_NOT_FOUND))
      (agreement (unwrap! (contract-call? .Smart-Contract-Rental-Agreement get-agreement (get agreement-id claim)) ERR_AGREEMENT_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender (get tenant agreement)) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status claim) "pending") ERR_CLAIM_ALREADY_RESOLVED)
    (asserts! (<= stacks-block-height (get dispute-deadline claim)) ERR_DISPUTE_PERIOD_EXPIRED)
    
    (map-set claim-disputes claim-id
      {
        disputed-by: tx-sender,
        dispute-reason: dispute-reason,
        disputed-at: stacks-block-height,
        resolved: false
      }
    )
    
    (map-set insurance-claims claim-id
      (merge claim { status: "disputed" })
    )
    
    (ok true)
  )
)

(define-public (deposit-claim-escrow (claim-id uint))
  (let 
    (
      (claim (unwrap! (map-get? insurance-claims claim-id) ERR_CLAIM_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender (get claimant claim)) ERR_UNAUTHORIZED)
    (asserts! (or (is-eq (get status claim) "pending") (is-eq (get status claim) "disputed")) ERR_CLAIM_ALREADY_RESOLVED)
    
    (try! (stx-transfer? (get claim-amount claim) tx-sender (as-contract tx-sender)))
    
    (map-set claim-escrow claim-id
      {
        deposited-amount: (get claim-amount claim),
        depositor: tx-sender,
        released: false
      }
    )
    
    (ok true)
  )
)

(define-public (resolve-claim (claim-id uint) (approved-amount uint))
  (let 
    (
      (claim (unwrap! (map-get? insurance-claims claim-id) ERR_CLAIM_NOT_FOUND))
      (escrow (map-get? claim-escrow claim-id))
      (agreement (unwrap! (contract-call? .Smart-Contract-Rental-Agreement get-agreement (get agreement-id claim)) ERR_AGREEMENT_NOT_FOUND))
      (final-amount (if (is-eq (get status claim) "disputed") 
                      (/ (get claim-amount claim) u2) 
                      approved-amount))
    )
    (asserts! (is-eq tx-sender (get claimant claim)) ERR_UNAUTHORIZED)
    (asserts! (not (is-eq (get status claim) "resolved")) ERR_CLAIM_ALREADY_RESOLVED)
    (asserts! (<= approved-amount (get claim-amount claim)) ERR_INVALID_AMOUNT)
    (asserts! (> stacks-block-height (get dispute-deadline claim)) ERR_DISPUTE_PERIOD_EXPIRED)
    
    (map-set insurance-claims claim-id
      (merge claim { 
        status: "resolved", 
        resolved-at: stacks-block-height,
        approved-amount: final-amount
      })
    )
    
    (match escrow
      escrow-data 
        (if (not (get released escrow-data))
          (begin
            (try! (as-contract (stx-transfer? final-amount tx-sender (get claimant claim))))
            (map-set claim-escrow claim-id
              (merge escrow-data { released: true }))
            (ok true)
          )
          (ok true)
        )
      (ok true)
    )
  )
)

(define-read-only (get-claim (claim-id uint))
  (map-get? insurance-claims claim-id)
)

(define-read-only (get-claim-dispute (claim-id uint))
  (map-get? claim-disputes claim-id)
)

(define-read-only (get-claim-escrow (claim-id uint))
  (map-get? claim-escrow claim-id)
)

(define-read-only (get-total-claims)
  (ok (var-get claim-counter))
)
