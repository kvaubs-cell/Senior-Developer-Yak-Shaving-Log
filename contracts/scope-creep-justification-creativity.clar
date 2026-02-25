;; scope-creep-justification-creativity.clar
;; While we're here, let's add rate limiting, caching, and distributed tracing

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-justification-not-found (err u201))
(define-constant err-invalid-score (err u202))
(define-constant err-already-voted (err u203))
(define-constant err-cannot-vote-own (err u204))
(define-constant err-invalid-category (err u205))

;; Creativity Score Thresholds
(define-constant creativity-genius u90)
(define-constant creativity-excellent u70)
(define-constant creativity-good u50)
(define-constant creativity-mediocre u30)

;; Justification Categories
(define-constant category-performance u1)
(define-constant category-security u2)
(define-constant category-scalability u3)
(define-constant category-maintainability u4)
(define-constant category-future-proofing u5)
(define-constant category-best-practices u6)

;; Data Variables
(define-data-var justification-counter uint u0)
(define-data-var total-creativity-score uint u0)
(define-data-var most-creative-score uint u0)
(define-data-var most-creative-id uint u0)

;; Data Maps
(define-map justifications
  { justification-id: uint }
  {
    developer: principal,
    original-feature: (string-ascii 200),
    added-features: (string-ascii 500),
    reasoning: (string-ascii 500),
    category: uint,
    creativity-score: uint,
    votes-count: uint,
    submitted-at: uint,
    while-we-are-here: bool
  }
)

(define-map feature-additions
  { justification-id: uint, feature-index: uint }
  {
    feature-name: (string-ascii 100),
    priority: uint,
    estimated-time: uint,
    actual-necessity: uint
  }
)

(define-map justification-votes
  { justification-id: uint, voter: principal }
  { vote-score: uint, voted-at: uint }
)

(define-map developer-creativity
  { developer: principal }
  {
    total-justifications: uint,
    average-creativity: uint,
    most-creative: uint,
    total-features-added: uint,
    best-justification-id: uint
  }
)

(define-map category-stats
  { category: uint }
  {
    total-justifications: uint,
    average-score: uint,
    highest-score: uint
  }
)

;; Read-only functions
(define-read-only (get-justification (justification-id uint))
  (map-get? justifications { justification-id: justification-id })
)

(define-read-only (get-feature-addition (justification-id uint) (feature-index uint))
  (map-get? feature-additions { justification-id: justification-id, feature-index: feature-index })
)

(define-read-only (get-vote (justification-id uint) (voter principal))
  (map-get? justification-votes { justification-id: justification-id, voter: voter })
)

(define-read-only (get-developer-creativity (developer principal))
  (map-get? developer-creativity { developer: developer })
)

(define-read-only (get-category-stats (category uint))
  (map-get? category-stats { category: category })
)

(define-read-only (get-justification-counter)
  (ok (var-get justification-counter))
)

(define-read-only (get-most-creative)
  (ok { id: (var-get most-creative-id), score: (var-get most-creative-score) })
)

(define-read-only (assess-creativity-level (score uint))
  (ok
    (if (>= score creativity-genius)
      "genius"
      (if (>= score creativity-excellent)
        "excellent"
        (if (>= score creativity-good)
          "good"
          (if (>= score creativity-mediocre)
            "mediocre"
            "needs-improvement"
          )
        )
      )
    )
  )
)

;; Public functions
(define-public (submit-justification 
    (original-feature (string-ascii 200))
    (added-features (string-ascii 500))
    (reasoning (string-ascii 500))
    (category uint)
    (while-we-are-here bool)
  )
  (let
    (
      (new-id (+ (var-get justification-counter) u1))
      (initial-score (if while-we-are-here u50 u30))
    )
    (asserts! (<= category category-best-practices) err-invalid-category)
    (asserts! (>= category category-performance) err-invalid-category)
    
    (var-set justification-counter new-id)
    
    (map-set justifications
      { justification-id: new-id }
      {
        developer: tx-sender,
        original-feature: original-feature,
        added-features: added-features,
        reasoning: reasoning,
        category: category,
        creativity-score: initial-score,
        votes-count: u0,
        submitted-at: stacks-block-height,
        while-we-are-here: while-we-are-here
      }
    )
    
    ;; Update category stats
    (update-category-stats category initial-score)
    
    (ok new-id)
  )
)

(define-public (add-feature-detail
    (justification-id uint)
    (feature-index uint)
    (feature-name (string-ascii 100))
    (priority uint)
    (estimated-time uint)
    (actual-necessity uint)
  )
  (let
    (
      (justification (unwrap! (map-get? justifications { justification-id: justification-id }) err-justification-not-found))
    )
    (asserts! (is-eq (get developer justification) tx-sender) err-owner-only)
    (asserts! (<= actual-necessity u100) err-invalid-score)
    
    (map-set feature-additions
      { justification-id: justification-id, feature-index: feature-index }
      {
        feature-name: feature-name,
        priority: priority,
        estimated-time: estimated-time,
        actual-necessity: actual-necessity
      }
    )
    
    (ok true)
  )
)

(define-public (vote-on-creativity (justification-id uint) (score uint))
  (let
    (
      (justification (unwrap! (map-get? justifications { justification-id: justification-id }) err-justification-not-found))
      (existing-vote (map-get? justification-votes { justification-id: justification-id, voter: tx-sender }))
    )
    (asserts! (not (is-eq (get developer justification) tx-sender)) err-cannot-vote-own)
    (asserts! (is-none existing-vote) err-already-voted)
    (asserts! (<= score u100) err-invalid-score)
    
    ;; Record vote
    (map-set justification-votes
      { justification-id: justification-id, voter: tx-sender }
      { vote-score: score, voted-at: stacks-block-height }
    )
    
    ;; Update justification
    (let
      (
        (current-votes (get votes-count justification))
        (current-score (get creativity-score justification))
        (new-votes (+ current-votes u1))
        (new-score (/ (+ (* current-score current-votes) score) new-votes))
      )
      (map-set justifications
        { justification-id: justification-id }
        (merge justification {
          creativity-score: new-score,
          votes-count: new-votes
        })
      )
      
      ;; Update global most creative if necessary
      (if (> new-score (var-get most-creative-score))
        (begin
          (var-set most-creative-score new-score)
          (var-set most-creative-id justification-id)
        )
        true
      )
      
      ;; Update developer stats
      (update-developer-stats (get developer justification) justification-id new-score)
      
      (ok new-score)
    )
  )
)

;; Private functions
(define-private (update-category-stats (category uint) (score uint))
  (let
    (
      (current-stats (default-to
        { total-justifications: u0, average-score: u0, highest-score: u0 }
        (map-get? category-stats { category: category })
      ))
      (new-total (+ (get total-justifications current-stats) u1))
      (current-avg (get average-score current-stats))
      (current-highest (get highest-score current-stats))
    )
    (map-set category-stats
      { category: category }
      {
        total-justifications: new-total,
        average-score: (/ (+ (* current-avg (- new-total u1)) score) new-total),
        highest-score: (if (> score current-highest) score current-highest)
      }
    )
    true
  )
)

(define-private (update-developer-stats (developer principal) (justification-id uint) (new-score uint))
  (let
    (
      (current-stats (default-to
        { total-justifications: u0, average-creativity: u0, most-creative: u0, total-features-added: u0, best-justification-id: u0 }
        (map-get? developer-creativity { developer: developer })
      ))
      (new-total (+ (get total-justifications current-stats) u1))
      (current-avg (get average-creativity current-stats))
      (current-best (get most-creative current-stats))
    )
    (map-set developer-creativity
      { developer: developer }
      {
        total-justifications: new-total,
        average-creativity: (/ (+ (* current-avg (- new-total u1)) new-score) new-total),
        most-creative: (if (> new-score current-best) new-score current-best),
        total-features-added: (+ (get total-features-added current-stats) u1),
        best-justification-id: (if (> new-score current-best) justification-id (get best-justification-id current-stats))
      }
    )
    true
  )
)

(define-public (get-justification-quality (justification-id uint))
  (let
    (
      (justification (unwrap! (map-get? justifications { justification-id: justification-id }) err-justification-not-found))
      (score (get creativity-score justification))
    )
    (ok {
      score: score,
      level: (unwrap! (assess-creativity-level score) err-invalid-score),
      votes: (get votes-count justification),
      while-we-are-here-bonus: (get while-we-are-here justification)
    })
  )
)

;; title: scope-creep-justification-creativity
;; version:
;; summary:
;; description:

;; traits
;;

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

