(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_AGREEMENT_NOT_FOUND (err u101))
(define-constant ERR_AGREEMENT_ALREADY_EXISTS (err u102))
(define-constant ERR_INVALID_AMOUNT (err u103))
(define-constant ERR_AGREEMENT_NOT_ACTIVE (err u104))
(define-constant ERR_INSUFFICIENT_DEPOSIT (err u105))
(define-constant ERR_RENT_NOT_DUE (err u106))
(define-constant ERR_RENT_ALREADY_PAID (err u107))
(define-constant ERR_AGREEMENT_EXPIRED (err u108))
(define-constant ERR_EARLY_TERMINATION (err u109))
(define-constant ERR_INVALID_DURATION (err u110))

(define-data-var agreement-counter uint u0)

(define-constant ERR_INVALID_URGENCY (err u111))
(define-constant ERR_REQUEST_NOT_FOUND (err u112))
(define-constant ERR_REQUEST_ALREADY_COMPLETED (err u113))

(define-data-var maintenance-counter uint u0)

(define-map rental-agreements
  uint
  {
    landlord: principal,
    tenant: principal,
    monthly-rent: uint,
    security-deposit: uint,
    start-block: uint,
    end-block: uint,
    deposit-paid: bool,
    active: bool,
    terminated: bool
  }
)

(define-map rent-payments
  { agreement-id: uint, period: uint }
  {
    amount: uint,
    paid-at-block: uint,
    due-block: uint,
    paid: bool
  }
)

(define-map tenant-deposits
  uint
  {
    amount: uint,
    deposited-at: uint,
    refunded: bool
  }
)

(define-map agreement-violations
  { agreement-id: uint, violation-id: uint }
  {
    violation-type: (string-ascii 50),
    penalty-amount: uint,
    reported-at: uint,
    resolved: bool
  }
)

(define-data-var violation-counter uint u0)

(define-public (create-rental-agreement 
  (tenant principal) 
  (monthly-rent uint) 
  (security-deposit uint) 
  (duration-blocks uint))
  (let 
    (
      (agreement-id (+ (var-get agreement-counter) u1))
      (start-block stacks-block-height)
      (end-block (+ stacks-block-height duration-blocks))
    )
    (asserts! (> monthly-rent u0) ERR_INVALID_AMOUNT)
    (asserts! (> security-deposit u0) ERR_INVALID_AMOUNT)
    (asserts! (> duration-blocks u0) ERR_INVALID_DURATION)
    
    (map-set rental-agreements agreement-id
      {
        landlord: tx-sender,
        tenant: tenant,
        monthly-rent: monthly-rent,
        security-deposit: security-deposit,
        start-block: start-block,
        end-block: end-block,
        deposit-paid: false,
        active: false,
        terminated: false
      }
    )
    
    (var-set agreement-counter agreement-id)
    (ok agreement-id)
  )
)

(define-public (pay-security-deposit (agreement-id uint))
  (let 
    (
      (agreement (unwrap! (map-get? rental-agreements agreement-id) ERR_AGREEMENT_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender (get tenant agreement)) ERR_UNAUTHORIZED)
    (asserts! (not (get deposit-paid agreement)) ERR_INSUFFICIENT_DEPOSIT)
    
    (try! (stx-transfer? (get security-deposit agreement) tx-sender (as-contract tx-sender)))
    
    (map-set rental-agreements agreement-id
      (merge agreement { deposit-paid: true, active: true })
    )
    
    (map-set tenant-deposits agreement-id
      {
        amount: (get security-deposit agreement),
        deposited-at: stacks-block-height,
        refunded: false
      }
    )
    
    (ok true)
  )
)

(define-public (pay-monthly-rent (agreement-id uint) (period uint))
  (let 
    (
      (agreement (unwrap! (map-get? rental-agreements agreement-id) ERR_AGREEMENT_NOT_FOUND))
      (rent-key { agreement-id: agreement-id, period: period })
      (due-block (+ (get start-block agreement) (* period u4320)))
      (late-fee (if (> stacks-block-height (+ due-block u1440)) (/ (get monthly-rent agreement) u10) u0))
      (total-amount (+ (get monthly-rent agreement) late-fee))
    )
    (asserts! (is-eq tx-sender (get tenant agreement)) ERR_UNAUTHORIZED)
    (asserts! (get active agreement) ERR_AGREEMENT_NOT_ACTIVE)
    (asserts! (not (get terminated agreement)) ERR_AGREEMENT_NOT_ACTIVE)
    (asserts! (<= stacks-block-height (get end-block agreement)) ERR_AGREEMENT_EXPIRED)
    
    (match (map-get? rent-payments rent-key)
      existing-payment (asserts! (not (get paid existing-payment)) ERR_RENT_ALREADY_PAID)
      true
    )
    
    (try! (stx-transfer? total-amount tx-sender (get landlord agreement)))
    
    (map-set rent-payments rent-key
      {
        amount: total-amount,
        paid-at-block: stacks-block-height,
        due-block: due-block,
        paid: true
      }
    )
    
    (ok total-amount)
  )
)

(define-public (report-violation (agreement-id uint) (violation-type (string-ascii 50)) (penalty-amount uint))
  (let 
    (
      (agreement (unwrap! (map-get? rental-agreements agreement-id) ERR_AGREEMENT_NOT_FOUND))
      (violation-id (+ (var-get violation-counter) u1))
    )
    (asserts! (is-eq tx-sender (get landlord agreement)) ERR_UNAUTHORIZED)
    (asserts! (get active agreement) ERR_AGREEMENT_NOT_ACTIVE)
    
    (map-set agreement-violations 
      { agreement-id: agreement-id, violation-id: violation-id }
      {
        violation-type: violation-type,
        penalty-amount: penalty-amount,
        reported-at: stacks-block-height,
        resolved: false
      }
    )
    
    (var-set violation-counter violation-id)
    (ok violation-id)
  )
)

(define-public (resolve-violation (agreement-id uint) (violation-id uint) (pay-penalty bool))
  (let 
    (
      (agreement (unwrap! (map-get? rental-agreements agreement-id) ERR_AGREEMENT_NOT_FOUND))
      (violation-key { agreement-id: agreement-id, violation-id: violation-id })
      (violation (unwrap! (map-get? agreement-violations violation-key) ERR_AGREEMENT_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender (get tenant agreement)) ERR_UNAUTHORIZED)
    (asserts! (not (get resolved violation)) ERR_AGREEMENT_NOT_ACTIVE)
    
    (if pay-penalty
      (try! (stx-transfer? (get penalty-amount violation) tx-sender (get landlord agreement)))
      true
    )
    
    (map-set agreement-violations violation-key
      (merge violation { resolved: true })
    )
    
    (ok true)
  )
)

(define-public (terminate-agreement (agreement-id uint) (early-termination bool))
  (let 
    (
      (agreement (unwrap! (map-get? rental-agreements agreement-id) ERR_AGREEMENT_NOT_FOUND))
      (deposit (unwrap! (map-get? tenant-deposits agreement-id) ERR_AGREEMENT_NOT_FOUND))
      (penalty (if early-termination (get monthly-rent agreement) u0))
      (refund-amount (if (>= (get amount deposit) penalty) 
                      (- (get amount deposit) penalty) 
                      u0))
    )
    (asserts! (or (is-eq tx-sender (get landlord agreement)) 
                  (is-eq tx-sender (get tenant agreement))) ERR_UNAUTHORIZED)
    (asserts! (get active agreement) ERR_AGREEMENT_NOT_ACTIVE)
    (asserts! (not (get terminated agreement)) ERR_AGREEMENT_NOT_ACTIVE)
    
    (if early-termination
      (asserts! (is-eq tx-sender (get tenant agreement)) ERR_EARLY_TERMINATION)
      true
    )
    
    (map-set rental-agreements agreement-id
      (merge agreement { active: false, terminated: true })
    )
    
    (if (> refund-amount u0)
      (try! (as-contract (stx-transfer? refund-amount tx-sender (get tenant agreement))))
      true
    )
    
    (map-set tenant-deposits agreement-id
      (merge deposit { refunded: true })
    )
    
    (ok refund-amount)
  )
)

(define-public (extend-agreement (agreement-id uint) (additional-blocks uint))
  (let 
    (
      (agreement (unwrap! (map-get? rental-agreements agreement-id) ERR_AGREEMENT_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender (get landlord agreement)) ERR_UNAUTHORIZED)
    (asserts! (get active agreement) ERR_AGREEMENT_NOT_ACTIVE)
    (asserts! (> additional-blocks u0) ERR_INVALID_DURATION)
    
    (map-set rental-agreements agreement-id
      (merge agreement { end-block: (+ (get end-block agreement) additional-blocks) })
    )
    
    (ok (+ (get end-block agreement) additional-blocks))
  )
)

(define-read-only (get-agreement (agreement-id uint))
  (map-get? rental-agreements agreement-id)
)

(define-read-only (get-rent-payment (agreement-id uint) (period uint))
  (map-get? rent-payments { agreement-id: agreement-id, period: period })
)

(define-read-only (get-deposit-info (agreement-id uint))
  (map-get? tenant-deposits agreement-id)
)

(define-read-only (get-violation (agreement-id uint) (violation-id uint))
  (map-get? agreement-violations { agreement-id: agreement-id, violation-id: violation-id })
)

(define-read-only (is-rent-overdue (agreement-id uint) (period uint))
  (let 
    (
      (agreement (unwrap! (map-get? rental-agreements agreement-id) (err false)))
      (due-block (+ (get start-block agreement) (* period u4320)))
      (payment (map-get? rent-payments { agreement-id: agreement-id, period: period }))
    )
    (match payment
      existing-payment (ok false)
      (ok (> stacks-block-height due-block))
    )
  )
)

(define-read-only (calculate-late-fee (agreement-id uint) (period uint))
  (let 
    (
      (agreement (unwrap! (map-get? rental-agreements agreement-id) (err u0)))
      (due-block (+ (get start-block agreement) (* period u4320)))
      (days-late (if (> stacks-block-height (+ due-block u1440)) 
                    (/ (- stacks-block-height due-block) u144) 
                    u0))
    )
    (ok (if (> days-late u0) (/ (get monthly-rent agreement) u10) u0))
  )
)

(define-read-only (get-agreement-status (agreement-id uint))
  (let 
    (
      (agreement (unwrap! (map-get? rental-agreements agreement-id) (err "not-found")))
    )
    (ok 
      (if (get terminated agreement)
        "terminated"
        (if (get active agreement)
          (if (> stacks-block-height (get end-block agreement))
            "expired"
            "active")
          "pending")))
  )
)

(define-read-only (get-total-agreements)
  (ok (var-get agreement-counter))
)


(define-map maintenance-requests
  uint
  {
    agreement-id: uint,
    tenant: principal,
    landlord: principal,
    title: (string-ascii 50),
    description: (string-ascii 200),
    urgency: (string-ascii 10),
    estimated-cost: uint,
    actual-cost: uint,
    status: (string-ascii 20),
    submitted-at: uint,
    responded-at: uint,
    completed-at: uint
  }
)

(define-public (submit-maintenance-request 
  (agreement-id uint) 
  (title (string-ascii 50)) 
  (description (string-ascii 200)) 
  (urgency (string-ascii 10)) 
  (estimated-cost uint))
  (let 
    (
      (agreement (unwrap! (map-get? rental-agreements agreement-id) ERR_AGREEMENT_NOT_FOUND))
      (request-id (+ (var-get maintenance-counter) u1))
    )
    (asserts! (is-eq tx-sender (get tenant agreement)) ERR_UNAUTHORIZED)
    (asserts! (get active agreement) ERR_AGREEMENT_NOT_ACTIVE)
    (asserts! (or (is-eq urgency "low") (is-eq urgency "medium") (is-eq urgency "high") (is-eq urgency "emergency")) ERR_INVALID_URGENCY)
    
    (map-set maintenance-requests request-id
      {
        agreement-id: agreement-id,
        tenant: (get tenant agreement),
        landlord: (get landlord agreement),
        title: title,
        description: description,
        urgency: urgency,
        estimated-cost: estimated-cost,
        actual-cost: u0,
        status: "submitted",
        submitted-at: stacks-block-height,
        responded-at: u0,
        completed-at: u0
      }
    )
    
    (var-set maintenance-counter request-id)
    (ok request-id)
  )
)

(define-public (respond-to-maintenance (request-id uint) (status (string-ascii 20)) (actual-cost uint))
  (let 
    (
      (request (unwrap! (map-get? maintenance-requests request-id) ERR_REQUEST_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender (get landlord request)) ERR_UNAUTHORIZED)
    (asserts! (not (is-eq (get status request) "completed")) ERR_REQUEST_ALREADY_COMPLETED)
    
    (map-set maintenance-requests request-id
      (merge request { 
        status: status, 
        actual-cost: actual-cost, 
        responded-at: stacks-block-height,
        completed-at: (if (is-eq status "completed") stacks-block-height u0)
      })
    )
    
    (ok true)
  )
)

(define-read-only (get-maintenance-request (request-id uint))
  (map-get? maintenance-requests request-id)
)

(define-read-only (get-total-maintenance-requests)
  (ok (var-get maintenance-counter))
)


(define-map rent-escrow-accounts
  uint
  {
    total-deposited: uint,
    total-withdrawn: uint,
    periods-funded: uint,
    last-withdrawal-period: uint,
    active: bool
  }
)

(define-public (fund-rent-escrow (agreement-id uint) (num-periods uint))
  (let
    (
      (agreement (unwrap! (map-get? rental-agreements agreement-id) ERR_AGREEMENT_NOT_FOUND))
      (escrow (default-to 
        {total-deposited: u0, total-withdrawn: u0, periods-funded: u0, last-withdrawal-period: u0, active: false}
        (map-get? rent-escrow-accounts agreement-id)))
      (total-amount (* (get monthly-rent agreement) num-periods))
    )
    (asserts! (is-eq tx-sender (get tenant agreement)) ERR_UNAUTHORIZED)
    (asserts! (get active agreement) ERR_AGREEMENT_NOT_ACTIVE)
    (asserts! (> num-periods u0) ERR_INVALID_AMOUNT)
    
    (try! (stx-transfer? total-amount tx-sender (as-contract tx-sender)))
    
    (map-set rent-escrow-accounts agreement-id
      {
        total-deposited: (+ (get total-deposited escrow) total-amount),
        total-withdrawn: (get total-withdrawn escrow),
        periods-funded: (+ (get periods-funded escrow) num-periods),
        last-withdrawal-period: (get last-withdrawal-period escrow),
        active: true
      }
    )
    (ok total-amount)
  )
)

(define-public (withdraw-from-escrow (agreement-id uint) (period uint))
  (let
    (
      (agreement (unwrap! (map-get? rental-agreements agreement-id) ERR_AGREEMENT_NOT_FOUND))
      (escrow (unwrap! (map-get? rent-escrow-accounts agreement-id) ERR_AGREEMENT_NOT_FOUND))
      (rent-key {agreement-id: agreement-id, period: period})
      (due-block (+ (get start-block agreement) (* period u4320)))
      (monthly-rent (get monthly-rent agreement))
    )
    (asserts! (is-eq tx-sender (get landlord agreement)) ERR_UNAUTHORIZED)
    (asserts! (get active escrow) ERR_AGREEMENT_NOT_ACTIVE)
    (asserts! (>= stacks-block-height due-block) ERR_RENT_NOT_DUE)
    (asserts! (> (get periods-funded escrow) (get last-withdrawal-period escrow)) ERR_INSUFFICIENT_DEPOSIT)
    
    (match (map-get? rent-payments rent-key)
      existing-payment (asserts! (not (get paid existing-payment)) ERR_RENT_ALREADY_PAID)
      true
    )
    
    (try! (as-contract (stx-transfer? monthly-rent tx-sender (get landlord agreement))))
    
    (map-set rent-escrow-accounts agreement-id
      (merge escrow {
        total-withdrawn: (+ (get total-withdrawn escrow) monthly-rent),
        last-withdrawal-period: period
      })
    )
    
    (map-set rent-payments rent-key
      {
        amount: monthly-rent,
        paid-at-block: stacks-block-height,
        due-block: due-block,
        paid: true
      }
    )
    (ok monthly-rent)
  )
)

(define-read-only (get-escrow-balance (agreement-id uint))
  (match (map-get? rent-escrow-accounts agreement-id)
    escrow (ok {
      available: (- (get total-deposited escrow) (get total-withdrawn escrow)),
      periods-remaining: (- (get periods-funded escrow) (get last-withdrawal-period escrow))
    })
    (err ERR_AGREEMENT_NOT_FOUND)
  )
)