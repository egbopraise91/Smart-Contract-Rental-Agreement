(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_AGREEMENT_NOT_FOUND (err u201))
(define-constant ERR_SCHEDULE_NOT_FOUND (err u202))
(define-constant ERR_SCHEDULE_EXISTS (err u203))
(define-constant ERR_INVALID_GRACE_PERIOD (err u204))
(define-constant ERR_PAYMENT_NOT_DUE (err u205))
(define-constant ERR_GRACE_PERIOD_EXPIRED (err u206))
(define-constant ERR_SCHEDULE_CANCELLED (err u207))
(define-constant ERR_ALREADY_PAID (err u208))

(define-map payment-schedules
  uint
  {
    tenant: principal,
    landlord: principal,
    grace-period-blocks: uint,
    auto-pay-enabled: bool,
    cancelled: bool,
    default-triggered: bool,
    created-at: uint
  }
)

(define-map schedule-payments
  { agreement-id: uint, period: uint }
  {
    due-block: uint,
    grace-expiry-block: uint,
    executed: bool,
    executed-at: uint,
    in-default: bool
  }
)

(define-public (create-payment-schedule (agreement-id uint) (grace-period-blocks uint))
  (let
    (
      (agreement (unwrap! (contract-call? .Smart-Contract-Rental-Agreement get-agreement agreement-id) ERR_AGREEMENT_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender (get tenant agreement)) ERR_UNAUTHORIZED)
    (asserts! (get active agreement) ERR_UNAUTHORIZED)
    (asserts! (is-none (map-get? payment-schedules agreement-id)) ERR_SCHEDULE_EXISTS)
    (asserts! (and (>= grace-period-blocks u144) (<= grace-period-blocks u2016)) ERR_INVALID_GRACE_PERIOD)
    
    (map-set payment-schedules agreement-id
      {
        tenant: (get tenant agreement),
        landlord: (get landlord agreement),
        grace-period-blocks: grace-period-blocks,
        auto-pay-enabled: true,
        cancelled: false,
        default-triggered: false,
        created-at: stacks-block-height
      }
    )
    (ok true)
  )
)

(define-public (execute-scheduled-payment (agreement-id uint) (period uint))
  (let
    (
      (agreement (unwrap! (contract-call? .Smart-Contract-Rental-Agreement get-agreement agreement-id) ERR_AGREEMENT_NOT_FOUND))
      (schedule (unwrap! (map-get? payment-schedules agreement-id) ERR_SCHEDULE_NOT_FOUND))
      (payment-key { agreement-id: agreement-id, period: period })
      (due-block (+ (get start-block agreement) (* period u4320)))
      (grace-expiry (+ due-block (get grace-period-blocks schedule)))
      (schedule-payment (default-to 
        { due-block: due-block, grace-expiry-block: grace-expiry, executed: false, executed-at: u0, in-default: false }
        (map-get? schedule-payments payment-key)))
    )
    (asserts! (is-eq tx-sender (get landlord agreement)) ERR_UNAUTHORIZED)
    (asserts! (get auto-pay-enabled schedule) ERR_SCHEDULE_CANCELLED)
    (asserts! (not (get cancelled schedule)) ERR_SCHEDULE_CANCELLED)
    (asserts! (>= stacks-block-height due-block) ERR_PAYMENT_NOT_DUE)
    (asserts! (<= stacks-block-height grace-expiry) ERR_GRACE_PERIOD_EXPIRED)
    (asserts! (not (get executed schedule-payment)) ERR_ALREADY_PAID)
    
    (try! (contract-call? .Smart-Contract-Rental-Agreement pay-monthly-rent agreement-id period))
    
    (map-set schedule-payments payment-key
      (merge schedule-payment { executed: true, executed-at: stacks-block-height })
    )
    (ok true)
  )
)

(define-public (trigger-default (agreement-id uint) (period uint))
  (let
    (
      (schedule (unwrap! (map-get? payment-schedules agreement-id) ERR_SCHEDULE_NOT_FOUND))
      (payment-key { agreement-id: agreement-id, period: period })
      (schedule-payment (unwrap! (map-get? schedule-payments payment-key) ERR_SCHEDULE_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender (get landlord schedule)) ERR_UNAUTHORIZED)
    (asserts! (> stacks-block-height (get grace-expiry-block schedule-payment)) ERR_GRACE_PERIOD_EXPIRED)
    (asserts! (not (get executed schedule-payment)) ERR_ALREADY_PAID)
    
    (map-set schedule-payments payment-key
      (merge schedule-payment { in-default: true })
    )
    
    (map-set payment-schedules agreement-id
      (merge schedule { default-triggered: true, auto-pay-enabled: false })
    )
    (ok true)
  )
)

(define-public (cancel-schedule (agreement-id uint))
  (let
    (
      (schedule (unwrap! (map-get? payment-schedules agreement-id) ERR_SCHEDULE_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender (get tenant schedule)) ERR_UNAUTHORIZED)
    (asserts! (not (get cancelled schedule)) ERR_SCHEDULE_CANCELLED)
    
    (map-set payment-schedules agreement-id
      (merge schedule { auto-pay-enabled: false, cancelled: true })
    )
    (ok true)
  )
)

(define-read-only (get-payment-schedule (agreement-id uint))
  (map-get? payment-schedules agreement-id)
)

(define-read-only (get-scheduled-payment-status (agreement-id uint) (period uint))
  (map-get? schedule-payments { agreement-id: agreement-id, period: period })
)

(define-read-only (is-in-grace-period (agreement-id uint) (period uint))
  (let
    (
      (schedule-payment (map-get? schedule-payments { agreement-id: agreement-id, period: period }))
    )
    (match schedule-payment
      payment (ok (and 
        (>= stacks-block-height (get due-block payment))
        (<= stacks-block-height (get grace-expiry-block payment))
        (not (get executed payment))))
      (ok false)
    )
  )
)
