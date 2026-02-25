;; rabbit-hole-depth-measurement.clar
;; Tracks how a single file change cascades into refactoring 47 modules for 'consistency'

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-task-not-found (err u101))
(define-constant err-invalid-depth (err u102))
(define-constant err-task-already-exists (err u103))
(define-constant err-module-not-found (err u104))
(define-constant err-invalid-status (err u105))

;; Data Variables
(define-data-var task-counter uint u0)
(define-data-var total-modules-refactored uint u0)
(define-data-var deepest-rabbit-hole uint u0)

;; Task Status Constants
(define-constant status-initiated u1)
(define-constant status-in-progress u2)
(define-constant status-completed u3)
(define-constant status-abandoned u4)

;; Data Maps
(define-map tasks
  { task-id: uint }
  {
    developer: principal,
    original-task: (string-ascii 200),
    initial-scope: uint,
    actual-modules: uint,
    depth-score: uint,
    status: uint,
    start-block: uint,
    end-block: uint,
    consistency-justification: (string-ascii 500)
  }
)

(define-map task-modules
  { task-id: uint, module-index: uint }
  {
    module-name: (string-ascii 100),
    reason: (string-ascii 200),
    added-at-block: uint
  }
)

(define-map developer-stats
  { developer: principal }
  {
    total-tasks: uint,
    total-modules: uint,
    average-depth: uint,
    deepest-hole: uint
  }
)

;; Read-only functions
(define-read-only (get-task (task-id uint))
  (map-get? tasks { task-id: task-id })
)

(define-read-only (get-task-module (task-id uint) (module-index uint))
  (map-get? task-modules { task-id: task-id, module-index: module-index })
)

(define-read-only (get-developer-stats (developer principal))
  (map-get? developer-stats { developer: developer })
)

(define-read-only (get-task-counter)
  (ok (var-get task-counter))
)

(define-read-only (get-total-modules-refactored)
  (ok (var-get total-modules-refactored))
)

(define-read-only (get-deepest-rabbit-hole)
  (ok (var-get deepest-rabbit-hole))
)

(define-read-only (calculate-depth-score (initial uint) (actual uint))
  (if (> actual initial)
    (ok (* (- actual initial) u10))
    (ok u0)
  )
)

;; Public functions
(define-public (start-task (original-task (string-ascii 200)) (initial-scope uint))
  (let
    (
      (new-task-id (+ (var-get task-counter) u1))
    )
    (asserts! (> initial-scope u0) err-invalid-depth)
    (var-set task-counter new-task-id)
    (map-set tasks
      { task-id: new-task-id }
      {
        developer: tx-sender,
        original-task: original-task,
        initial-scope: initial-scope,
        actual-modules: u0,
        depth-score: u0,
        status: status-initiated,
        start-block: stacks-block-height,
        end-block: u0,
        consistency-justification: ""
      }
    )
    (ok new-task-id)
  )
)

(define-public (add-module (task-id uint) (module-name (string-ascii 100)) (reason (string-ascii 200)))
  (let
    (
      (task (unwrap! (map-get? tasks { task-id: task-id }) err-task-not-found))
      (current-modules (get actual-modules task))
      (new-module-count (+ current-modules u1))
    )
    (asserts! (is-eq (get developer task) tx-sender) err-owner-only)
    (asserts! (or (is-eq (get status task) status-initiated) 
                  (is-eq (get status task) status-in-progress)) err-invalid-status)
    
    ;; Add module to task-modules map
    (map-set task-modules
      { task-id: task-id, module-index: new-module-count }
      {
        module-name: module-name,
        reason: reason,
        added-at-block: stacks-block-height
      }
    )
    
    ;; Update task with new module count and set to in-progress
    (map-set tasks
      { task-id: task-id }
      (merge task { 
        actual-modules: new-module-count,
        status: status-in-progress 
      })
    )
    
    ;; Update global counter
    (var-set total-modules-refactored (+ (var-get total-modules-refactored) u1))
    
    (ok new-module-count)
  )
)

(define-public (complete-task (task-id uint) (justification (string-ascii 500)))
  (let
    (
      (task (unwrap! (map-get? tasks { task-id: task-id }) err-task-not-found))
      (initial (get initial-scope task))
      (actual (get actual-modules task))
      (depth-score (unwrap! (calculate-depth-score initial actual) err-invalid-depth))
      (developer (get developer task))
      (dev-stats (default-to 
        { total-tasks: u0, total-modules: u0, average-depth: u0, deepest-hole: u0 }
        (map-get? developer-stats { developer: developer })
      ))
    )
    (asserts! (is-eq developer tx-sender) err-owner-only)
    (asserts! (is-eq (get status task) status-in-progress) err-invalid-status)
    
    ;; Update task
    (map-set tasks
      { task-id: task-id }
      (merge task {
        depth-score: depth-score,
        status: status-completed,
        end-block: stacks-block-height,
        consistency-justification: justification
      })
    )
    
    ;; Update developer stats
    (let
      (
        (new-total-tasks (+ (get total-tasks dev-stats) u1))
        (new-total-modules (+ (get total-modules dev-stats) actual))
        (new-deepest (if (> depth-score (get deepest-hole dev-stats)) 
                        depth-score 
                        (get deepest-hole dev-stats)))
      )
      (map-set developer-stats
        { developer: developer }
        {
          total-tasks: new-total-tasks,
          total-modules: new-total-modules,
          average-depth: (/ new-total-modules new-total-tasks),
          deepest-hole: new-deepest
        }
      )
    )
    
    ;; Update global deepest rabbit hole if necessary
    (if (> depth-score (var-get deepest-rabbit-hole))
      (var-set deepest-rabbit-hole depth-score)
      true
    )
    
    (ok depth-score)
  )
)

(define-public (abandon-task (task-id uint))
  (let
    (
      (task (unwrap! (map-get? tasks { task-id: task-id }) err-task-not-found))
    )
    (asserts! (is-eq (get developer task) tx-sender) err-owner-only)
    (map-set tasks
      { task-id: task-id }
      (merge task { status: status-abandoned, end-block: stacks-block-height })
    )
    (ok true)
  )
)

(define-public (update-justification (task-id uint) (new-justification (string-ascii 500)))
  (let
    (
      (task (unwrap! (map-get? tasks { task-id: task-id }) err-task-not-found))
    )
    (asserts! (is-eq (get developer task) tx-sender) err-owner-only)
    (map-set tasks
      { task-id: task-id }
      (merge task { consistency-justification: new-justification })
    )
    (ok true)
  )
)

;; title: rabbit-hole-depth-measurement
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

