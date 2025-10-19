;; Species Registry Contract
;; Maintains a decentralized database of local species observations and population trends.
;; Validates citizen science contributions, tracks biodiversity metrics over time, 
;; and identifies conservation priorities.

;; Error constants
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-SPECIES-NOT-FOUND (err u101))
(define-constant ERR-OBSERVATION-NOT-FOUND (err u102))
(define-constant ERR-INVALID-PARAMETERS (err u103))
(define-constant ERR-ALREADY-VALIDATED (err u104))
(define-constant ERR-INSUFFICIENT-VALIDATIONS (err u105))
(define-constant ERR-INVALID-CONSERVATION-STATUS (err u106))

;; Conservation status constants
(define-constant STATUS-LEAST-CONCERN u1)
(define-constant STATUS-NEAR-THREATENED u2)
(define-constant STATUS-VULNERABLE u3)
(define-constant STATUS-ENDANGERED u4)
(define-constant STATUS-CRITICALLY-ENDANGERED u5)

;; Data variables
(define-data-var contract-owner principal tx-sender)
(define-data-var next-observation-id uint u1)
(define-data-var min-validations-required uint u3)

;; Data maps

;; Species registry: species-name -> species info
(define-map species-registry
  {species-name: (string-ascii 100)}
  {
    scientific-name: (string-ascii 150),
    common-name: (string-ascii 100),
    conservation-status: uint,
    total-observations: uint,
    last-observation-block: uint,
    created-by: principal,
    created-at-block: uint
  }
)

;; Observations: observation-id -> observation details
(define-map observations
  {observation-id: uint}
  {
    species-name: (string-ascii 100),
    observer: principal,
    location-lat: int,
    location-lon: int,
    population-count: uint,
    observation-notes: (string-utf8 500),
    block-height: uint,
    validation-count: uint,
    is-validated: bool
  }
)

;; Validation tracking: {observation-id, validator} -> validation details
(define-map observation-validations
  {observation-id: uint, validator: principal}
  {
    is-valid: bool,
    validation-notes: (string-utf8 200),
    validated-at-block: uint
  }
)

;; Species population trends: {species-name, time-period} -> trend data
(define-map population-trends
  {species-name: (string-ascii 100), start-block: uint, end-block: uint}
  {
    total-observations: uint,
    average-population: uint,
    trend-direction: (string-ascii 20),
    confidence-score: uint
  }
)

;; Observer reputation: observer -> reputation score
(define-map observer-reputation
  {observer: principal}
  {
    total-observations: uint,
    validated-observations: uint,
    reputation-score: uint,
    joined-at-block: uint
  }
)

;; Private functions

(define-private (is-valid-conservation-status (status uint))
  (and 
    (>= status STATUS-LEAST-CONCERN)
    (<= status STATUS-CRITICALLY-ENDANGERED)
  )
)

(define-private (calculate-reputation (total uint) (validated uint))
  (if (is-eq total u0)
    u0
    (* (/ (* validated u100) total) u10)
  )
)

(define-private (update-observer-reputation (observer principal) (is-new-validation bool))
  (let (
    (current-rep (default-to 
      {total-observations: u0, validated-observations: u0, reputation-score: u0, joined-at-block: stacks-block-height}
      (map-get? observer-reputation {observer: observer})
    ))
  )
    (let (
      (new-validated (if is-new-validation 
        (+ (get validated-observations current-rep) u1)
        (get validated-observations current-rep)
      ))
      (total-obs (get total-observations current-rep))
    )
      (map-set observer-reputation 
        {observer: observer}
        (merge current-rep {
          validated-observations: new-validated,
          reputation-score: (calculate-reputation total-obs new-validated)
        })
      )
    )
  )
)

;; Public functions

;; Register a new species in the registry
(define-public (register-species (species-name (string-ascii 100)) 
                                (scientific-name (string-ascii 150))
                                (common-name (string-ascii 100))
                                (initial-status uint))
  (begin
    (asserts! (is-valid-conservation-status initial-status) ERR-INVALID-CONSERVATION-STATUS)
    (asserts! (is-none (map-get? species-registry {species-name: species-name})) ERR-INVALID-PARAMETERS)
    
    (map-set species-registry
      {species-name: species-name}
      {
        scientific-name: scientific-name,
        common-name: common-name,
        conservation-status: initial-status,
        total-observations: u0,
        last-observation-block: u0,
        created-by: tx-sender,
        created-at-block: stacks-block-height
      }
    )
    (ok species-name)
  )
)

;; Record a new species observation
(define-public (record-observation (species-name (string-ascii 100))
                                   (location-lat int)
                                   (location-lon int)
                                   (population-count uint)
                                   (notes (string-utf8 500)))
  (let (
    (observation-id (var-get next-observation-id))
    (species-info (unwrap! (map-get? species-registry {species-name: species-name}) ERR-SPECIES-NOT-FOUND))
  )
    (begin
      ;; Create the observation
      (map-set observations
        {observation-id: observation-id}
        {
          species-name: species-name,
          observer: tx-sender,
          location-lat: location-lat,
          location-lon: location-lon,
          population-count: population-count,
          observation-notes: notes,
          block-height: stacks-block-height,
          validation-count: u0,
          is-validated: false
        }
      )
      
      ;; Update species registry
      (map-set species-registry
        {species-name: species-name}
        (merge species-info {
          total-observations: (+ (get total-observations species-info) u1),
          last-observation-block: stacks-block-height
        })
      )
      
      ;; Update observer reputation
      (let (
        (current-rep (default-to 
          {total-observations: u0, validated-observations: u0, reputation-score: u0, joined-at-block: stacks-block-height}
          (map-get? observer-reputation {observer: tx-sender})
        ))
      )
        (map-set observer-reputation
          {observer: tx-sender}
          (merge current-rep {
            total-observations: (+ (get total-observations current-rep) u1),
            reputation-score: (calculate-reputation 
              (+ (get total-observations current-rep) u1)
              (get validated-observations current-rep)
            )
          })
        )
      )
      
      ;; Increment next observation ID
      (var-set next-observation-id (+ observation-id u1))
      (ok observation-id)
    )
  )
)

;; Validate an observation
(define-public (validate-observation (observation-id uint) (is-valid bool) (validation-notes (string-utf8 200)))
  (let (
    (observation (unwrap! (map-get? observations {observation-id: observation-id}) ERR-OBSERVATION-NOT-FOUND))
  )
    (begin
      ;; Ensure observer cannot validate their own observation
      (asserts! (not (is-eq tx-sender (get observer observation))) ERR-NOT-AUTHORIZED)
      
      ;; Ensure not already validated by this user
      (asserts! (is-none (map-get? observation-validations 
        {observation-id: observation-id, validator: tx-sender}))
        ERR-ALREADY-VALIDATED
      )
      
      ;; Record validation
      (map-set observation-validations
        {observation-id: observation-id, validator: tx-sender}
        {
          is-valid: is-valid,
          validation-notes: validation-notes,
          validated-at-block: stacks-block-height
        }
      )
      
      ;; Update observation validation count
      (let (
        (new-validation-count (+ (get validation-count observation) u1))
      )
        (map-set observations
          {observation-id: observation-id}
          (merge observation {
            validation-count: new-validation-count,
            is-validated: (>= new-validation-count (var-get min-validations-required))
          })
        )
        
        ;; Update observer reputation if observation is now validated
        (if (and is-valid (>= new-validation-count (var-get min-validations-required)))
          (update-observer-reputation (get observer observation) true)
          true
        )
      )
      
      (ok true)
    )
  )
)

;; Update conservation status (only contract owner)
(define-public (set-conservation-status (species-name (string-ascii 100)) (new-status uint))
  (let (
    (species-info (unwrap! (map-get? species-registry {species-name: species-name}) ERR-SPECIES-NOT-FOUND))
  )
    (begin
      (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-NOT-AUTHORIZED)
      (asserts! (is-valid-conservation-status new-status) ERR-INVALID-CONSERVATION-STATUS)
      
      (map-set species-registry
        {species-name: species-name}
        (merge species-info {conservation-status: new-status})
      )
      (ok new-status)
    )
  )
)

;; Calculate and store population trends
(define-public (calculate-population-trend (species-name (string-ascii 100)) 
                                          (start-block uint) 
                                          (end-block uint))
  (let (
    (species-info (unwrap! (map-get? species-registry {species-name: species-name}) ERR-SPECIES-NOT-FOUND))
  )
    (begin
      ;; This is a simplified trend calculation
      ;; In a real implementation, this would analyze observation data within the block range
      (map-set population-trends
        {species-name: species-name, start-block: start-block, end-block: end-block}
        {
          total-observations: (get total-observations species-info),
          average-population: u50, ;; Placeholder calculation
          trend-direction: "stable", ;; Placeholder
          confidence-score: u75 ;; Placeholder confidence
        }
      )
      (ok true)
    )
  )
)

;; Read-only functions

;; Get species information
(define-read-only (get-species-info (species-name (string-ascii 100)))
  (map-get? species-registry {species-name: species-name})
)

;; Get observation details
(define-read-only (get-observation (observation-id uint))
  (map-get? observations {observation-id: observation-id})
)

;; Get observer reputation
(define-read-only (get-observer-reputation (observer principal))
  (map-get? observer-reputation {observer: observer})
)

;; Get population trend data
(define-read-only (get-population-trend (species-name (string-ascii 100)) (start-block uint) (end-block uint))
  (map-get? population-trends {species-name: species-name, start-block: start-block, end-block: end-block})
)

;; Get validation for specific observation and validator
(define-read-only (get-validation (observation-id uint) (validator principal))
  (map-get? observation-validations {observation-id: observation-id, validator: validator})
)

;; Get contract owner
(define-read-only (get-contract-owner)
  (var-get contract-owner)
)

;; Get minimum validations required
(define-read-only (get-min-validations-required)
  (var-get min-validations-required)
)
