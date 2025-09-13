(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_AGREEMENT_NOT_FOUND (err u101))
(define-constant ERR_AGREEMENT_STILL_ACTIVE (err u114))
(define-constant ERR_ALREADY_RATED (err u115))
(define-constant ERR_INVALID_RATING (err u116))
(define-constant ERR_CANNOT_RATE_SELF (err u117))

(define-map user-ratings
  { rater: principal, rated: principal, agreement-id: uint }
  {
    rating: uint,
    comment: (string-ascii 100),
    submitted-at: uint
  }
)

(define-map user-reputation
  principal
  {
    total-score: uint,
    rating-count: uint,
    completed-agreements: uint
  }
)

(define-map agreement-ratings
  uint
  {
    landlord-rated: bool,
    tenant-rated: bool,
    landlord-rating: uint,
    tenant-rating: uint
  }
)

(define-public (rate-user (agreement-id uint) (rated-user principal) (rating uint) (comment (string-ascii 100)))
  (let 
    (
      (agreement (unwrap! (contract-call? .Smart-Contract-Rental-Agreement get-agreement agreement-id) ERR_AGREEMENT_NOT_FOUND))
      (rating-key { rater: tx-sender, rated: rated-user, agreement-id: agreement-id })
      (current-reputation (default-to { total-score: u0, rating-count: u0, completed-agreements: u0 } 
                                     (map-get? user-reputation rated-user)))
      (agreement-rating (default-to { landlord-rated: false, tenant-rated: false, landlord-rating: u0, tenant-rating: u0 } 
                                   (map-get? agreement-ratings agreement-id)))
    )
    (asserts! (and (>= rating u1) (<= rating u5)) ERR_INVALID_RATING)
    (asserts! (not (is-eq tx-sender rated-user)) ERR_CANNOT_RATE_SELF)
    (asserts! (or (is-eq tx-sender (get landlord agreement)) (is-eq tx-sender (get tenant agreement))) ERR_UNAUTHORIZED)
    (asserts! (or (is-eq rated-user (get landlord agreement)) (is-eq rated-user (get tenant agreement))) ERR_UNAUTHORIZED)
    (asserts! (get terminated agreement) ERR_AGREEMENT_STILL_ACTIVE)
    (asserts! (is-none (map-get? user-ratings rating-key)) ERR_ALREADY_RATED)
    
    (map-set user-ratings rating-key
      {
        rating: rating,
        comment: comment,
        submitted-at: stacks-block-height
      }
    )
    
    (map-set user-reputation rated-user
      {
        total-score: (+ (get total-score current-reputation) rating),
        rating-count: (+ (get rating-count current-reputation) u1),
        completed-agreements: (get completed-agreements current-reputation)
      }
    )
    
    (map-set agreement-ratings agreement-id
      (if (is-eq tx-sender (get landlord agreement))
        (merge agreement-rating { landlord-rated: true, landlord-rating: rating })
        (merge agreement-rating { tenant-rated: true, tenant-rating: rating })
      )
    )
    
    (ok true)
  )
)

(define-read-only (get-user-reputation (user principal))
  (map-get? user-reputation user)
)

(define-read-only (get-user-rating (rater principal) (rated principal) (agreement-id uint))
  (map-get? user-ratings { rater: rater, rated: rated, agreement-id: agreement-id })
)

(define-read-only (get-agreement-ratings (agreement-id uint))
  (map-get? agreement-ratings agreement-id)
)

(define-read-only (calculate-average-rating (user principal))
  (let 
    (
      (reputation (unwrap! (map-get? user-reputation user) (err u0)))
    )
    (if (> (get rating-count reputation) u0)
      (ok (/ (get total-score reputation) (get rating-count reputation)))
      (ok u0)
    )
  )
)