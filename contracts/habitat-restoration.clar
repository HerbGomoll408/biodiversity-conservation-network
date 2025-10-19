;; Habitat Restoration Contract
;; Coordinates community habitat restoration projects and tracks their ecological impact.
;; Manages volunteer coordination, resource allocation for restoration work, 
;; and long-term monitoring of restored areas.

;; Error constants
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-PROJECT-NOT-FOUND (err u201))
(define-constant ERR-VOLUNTEER-NOT-FOUND (err u202))
(define-constant ERR-INVALID-PARAMETERS (err u203))
(define-constant ERR-PROJECT-COMPLETED (err u204))
(define-constant ERR-INSUFFICIENT-RESOURCES (err u205))
(define-constant ERR-ALREADY-REGISTERED (err u206))
(define-constant ERR-INVALID-STATUS (err u207))

;; Project status constants
(define-constant STATUS-PLANNING u1)
(define-constant STATUS-ACTIVE u2)
(define-constant STATUS-MONITORING u3)
(define-constant STATUS-COMPLETED u4)
(define-constant STATUS-CANCELLED u5)

;; Resource type constants
(define-constant RESOURCE-FUNDING u1)
(define-constant RESOURCE-EQUIPMENT u2)
(define-constant RESOURCE-MATERIALS u3)
(define-constant RESOURCE-LABOR u4)

;; Data variables
(define-data-var contract-owner principal tx-sender)
(define-data-var next-project-id uint u1)
(define-data-var total-restoration-area uint u0)
(define-data-var total-active-projects uint u0)

;; Data maps

;; Restoration projects: project-id -> project details
(define-map restoration-projects
  {project-id: uint}
  {
    project-name: (string-ascii 100),
    location-name: (string-ascii 100),
    coordinates-lat: int,
    coordinates-lon: int,
    area-size: uint, ;; in square meters
    project-leader: principal,
    status: uint,
    start-date: uint, ;; block height
    target-completion: uint, ;; block height
    description: (string-utf8 500),
    ecosystem-type: (string-ascii 50),
    funding-target: uint,
    funding-received: uint,
    volunteer-count: uint,
    created-at-block: uint
  }
)

;; Project volunteers: {project-id, volunteer} -> volunteer details
(define-map project-volunteers
  {project-id: uint, volunteer: principal}
  {
    role: (string-ascii 50),
    hours-contributed: uint,
    skills: (string-ascii 200),
    registered-at-block: uint,
    is-active: bool
  }
)

;; Resource allocations: {project-id, resource-type} -> allocation details
(define-map resource-allocations
  {project-id: uint, resource-type: uint}
  {
    allocated-amount: uint,
    used-amount: uint,
    allocation-notes: (string-utf8 300),
    allocated-by: principal,
    allocated-at-block: uint
  }
)

;; Progress updates: {project-id, update-id} -> progress details
(define-map progress-updates
  {project-id: uint, update-id: uint}
  {
    update-description: (string-utf8 500),
    completion-percentage: uint,
    area-restored: uint,
    species-planted: uint,
    challenges: (string-utf8 300),
    updated-by: principal,
    update-block-height: uint
  }
)

;; Impact monitoring: {project-id, monitoring-date} -> impact metrics
(define-map impact-monitoring
  {project-id: uint, monitoring-date: uint}
  {
    biodiversity-score: uint,
    vegetation-coverage: uint,
    soil-quality-score: uint,
    water-retention-improvement: uint,
    carbon-sequestration: uint,
    wildlife-species-count: uint,
    monitoring-notes: (string-utf8 400),
    monitored-by: principal
  }
)

;; Volunteer profiles: volunteer -> profile details
(define-map volunteer-profiles
  {volunteer: principal}
  {
    total-projects: uint,
    total-hours: uint,
    expertise-areas: (string-ascii 200),
    volunteer-score: uint,
    joined-at-block: uint
  }
)

;; Private functions

(define-private (is-valid-status (status uint))
  (and 
    (>= status STATUS-PLANNING)
    (<= status STATUS-CANCELLED)
  )
)

(define-private (is-valid-resource-type (resource-type uint))
  (and 
    (>= resource-type RESOURCE-FUNDING)
    (<= resource-type RESOURCE-LABOR)
  )
)

(define-private (calculate-volunteer-score (total-projects uint) (total-hours uint))
  (+ (* total-projects u10) (/ total-hours u10))
)

(define-private (update-volunteer-profile (volunteer principal) (project-hours uint))
  (let (
    (current-profile (default-to 
      {total-projects: u0, total-hours: u0, expertise-areas: "", volunteer-score: u0, joined-at-block: stacks-block-height}
      (map-get? volunteer-profiles {volunteer: volunteer})
    ))
  )
    (let (
      (new-projects (+ (get total-projects current-profile) u1))
      (new-hours (+ (get total-hours current-profile) project-hours))
    )
      (map-set volunteer-profiles 
        {volunteer: volunteer}
        (merge current-profile {
          total-projects: new-projects,
          total-hours: new-hours,
          volunteer-score: (calculate-volunteer-score new-projects new-hours)
        })
      )
    )
  )
)

;; Public functions

;; Create a new restoration project
(define-public (create-project (project-name (string-ascii 100))
                              (location-name (string-ascii 100))
                              (coordinates-lat int)
                              (coordinates-lon int)
                              (area-size uint)
                              (target-completion uint)
                              (description (string-utf8 500))
                              (ecosystem-type (string-ascii 50))
                              (funding-target uint))
  (let (
    (project-id (var-get next-project-id))
  )
    (begin
      (asserts! (> area-size u0) ERR-INVALID-PARAMETERS)
      (asserts! (> target-completion stacks-block-height) ERR-INVALID-PARAMETERS)
      
      (map-set restoration-projects
        {project-id: project-id}
        {
          project-name: project-name,
          location-name: location-name,
          coordinates-lat: coordinates-lat,
          coordinates-lon: coordinates-lon,
          area-size: area-size,
          project-leader: tx-sender,
          status: STATUS-PLANNING,
          start-date: u0,
          target-completion: target-completion,
          description: description,
          ecosystem-type: ecosystem-type,
          funding-target: funding-target,
          funding-received: u0,
          volunteer-count: u0,
          created-at-block: stacks-block-height
        }
      )
      
      ;; Update counters
      (var-set next-project-id (+ project-id u1))
      (var-set total-active-projects (+ (var-get total-active-projects) u1))
      
      (ok project-id)
    )
  )
)

;; Register as a volunteer for a project
(define-public (register-volunteer (project-id uint)
                                   (role (string-ascii 50))
                                   (skills (string-ascii 200)))
  (let (
    (project-info (unwrap! (map-get? restoration-projects {project-id: project-id}) ERR-PROJECT-NOT-FOUND))
  )
    (begin
      ;; Ensure project is not completed or cancelled
      (asserts! (< (get status project-info) STATUS-COMPLETED) ERR-PROJECT-COMPLETED)
      
      ;; Ensure not already registered
      (asserts! (is-none (map-get? project-volunteers 
        {project-id: project-id, volunteer: tx-sender}))
        ERR-ALREADY-REGISTERED
      )
      
      ;; Register volunteer
      (map-set project-volunteers
        {project-id: project-id, volunteer: tx-sender}
        {
          role: role,
          hours-contributed: u0,
          skills: skills,
          registered-at-block: stacks-block-height,
          is-active: true
        }
      )
      
      ;; Update project volunteer count
      (map-set restoration-projects
        {project-id: project-id}
        (merge project-info {
          volunteer-count: (+ (get volunteer-count project-info) u1)
        })
      )
      
      (ok true)
    )
  )
)

;; Allocate resources to a project
(define-public (allocate-resources (project-id uint)
                                   (resource-type uint)
                                   (amount uint)
                                   (notes (string-utf8 300)))
  (let (
    (project-info (unwrap! (map-get? restoration-projects {project-id: project-id}) ERR-PROJECT-NOT-FOUND))
  )
    (begin
      (asserts! (is-valid-resource-type resource-type) ERR-INVALID-PARAMETERS)
      (asserts! (> amount u0) ERR-INVALID-PARAMETERS)
      
      ;; For funding, check if project leader or authorized user
      (if (is-eq resource-type RESOURCE-FUNDING)
        (asserts! (or (is-eq tx-sender (get project-leader project-info))
                      (is-eq tx-sender (var-get contract-owner)))
                  ERR-NOT-AUTHORIZED)
        true
      )
      
      ;; Update or create resource allocation
      (let (
        (current-allocation (default-to 
          {allocated-amount: u0, used-amount: u0, allocation-notes: u"", allocated-by: tx-sender, allocated-at-block: stacks-block-height}
          (map-get? resource-allocations {project-id: project-id, resource-type: resource-type})
        ))
      )
        (map-set resource-allocations
          {project-id: project-id, resource-type: resource-type}
          (merge current-allocation {
            allocated-amount: (+ (get allocated-amount current-allocation) amount),
            allocation-notes: notes,
            allocated-by: tx-sender,
            allocated-at-block: stacks-block-height
          })
        )
      )
      
      ;; If funding, update project funding
      (if (is-eq resource-type RESOURCE-FUNDING)
        (map-set restoration-projects
          {project-id: project-id}
          (merge project-info {
            funding-received: (+ (get funding-received project-info) amount)
          })
        )
        true
      )
      
      (ok amount)
    )
  )
)

;; Update project progress
(define-public (update-progress (project-id uint)
                               (update-id uint)
                               (description (string-utf8 500))
                               (completion-percentage uint)
                               (area-restored uint)
                               (species-planted uint)
                               (challenges (string-utf8 300)))
  (let (
    (project-info (unwrap! (map-get? restoration-projects {project-id: project-id}) ERR-PROJECT-NOT-FOUND))
  )
    (begin
      ;; Only project leader or volunteers can update
      (asserts! (or (is-eq tx-sender (get project-leader project-info))
                    (is-some (map-get? project-volunteers 
                      {project-id: project-id, volunteer: tx-sender})))
                ERR-NOT-AUTHORIZED)
      
      (asserts! (<= completion-percentage u100) ERR-INVALID-PARAMETERS)
      
      (map-set progress-updates
        {project-id: project-id, update-id: update-id}
        {
          update-description: description,
          completion-percentage: completion-percentage,
          area-restored: area-restored,
          species-planted: species-planted,
          challenges: challenges,
          updated-by: tx-sender,
          update-block-height: stacks-block-height
        }
      )
      
      ;; Update project status based on completion
      (if (is-eq completion-percentage u100)
        (map-set restoration-projects
          {project-id: project-id}
          (merge project-info {status: STATUS-COMPLETED})
        )
        (if (and (is-eq (get status project-info) STATUS-PLANNING) 
                 (> completion-percentage u0))
          (map-set restoration-projects
            {project-id: project-id}
            (merge project-info {
              status: STATUS-ACTIVE,
              start-date: stacks-block-height
            })
          )
          true
        )
      )
      
      (ok true)
    )
  )
)

;; Record impact monitoring data
(define-public (monitor-impact (project-id uint)
                              (monitoring-date uint)
                              (biodiversity-score uint)
                              (vegetation-coverage uint)
                              (soil-quality-score uint)
                              (water-retention-improvement uint)
                              (carbon-sequestration uint)
                              (wildlife-species-count uint)
                              (notes (string-utf8 400)))
  (let (
    (project-info (unwrap! (map-get? restoration-projects {project-id: project-id}) ERR-PROJECT-NOT-FOUND))
  )
    (begin
      ;; Only authorized users can monitor impact
      (asserts! (or (is-eq tx-sender (get project-leader project-info))
                    (is-eq tx-sender (var-get contract-owner)))
                ERR-NOT-AUTHORIZED)
      
      (map-set impact-monitoring
        {project-id: project-id, monitoring-date: monitoring-date}
        {
          biodiversity-score: biodiversity-score,
          vegetation-coverage: vegetation-coverage,
          soil-quality-score: soil-quality-score,
          water-retention-improvement: water-retention-improvement,
          carbon-sequestration: carbon-sequestration,
          wildlife-species-count: wildlife-species-count,
          monitoring-notes: notes,
          monitored-by: tx-sender
        }
      )
      
      (ok true)
    )
  )
)

;; Update project status
(define-public (update-project-status (project-id uint) (new-status uint))
  (let (
    (project-info (unwrap! (map-get? restoration-projects {project-id: project-id}) ERR-PROJECT-NOT-FOUND))
  )
    (begin
      (asserts! (is-eq tx-sender (get project-leader project-info)) ERR-NOT-AUTHORIZED)
      (asserts! (is-valid-status new-status) ERR-INVALID-STATUS)
      
      (map-set restoration-projects
        {project-id: project-id}
        (merge project-info {status: new-status})
      )
      
      (ok new-status)
    )
  )
)

;; Log volunteer hours
(define-public (log-volunteer-hours (project-id uint) (volunteer principal) (hours uint))
  (let (
    (project-info (unwrap! (map-get? restoration-projects {project-id: project-id}) ERR-PROJECT-NOT-FOUND))
    (volunteer-info (unwrap! (map-get? project-volunteers 
      {project-id: project-id, volunteer: volunteer}) ERR-VOLUNTEER-NOT-FOUND))
  )
    (begin
      ;; Only project leader can log hours
      (asserts! (is-eq tx-sender (get project-leader project-info)) ERR-NOT-AUTHORIZED)
      
      (map-set project-volunteers
        {project-id: project-id, volunteer: volunteer}
        (merge volunteer-info {
          hours-contributed: (+ (get hours-contributed volunteer-info) hours)
        })
      )
      
      ;; Update volunteer profile
      (update-volunteer-profile volunteer hours)
      
      (ok hours)
    )
  )
)

;; Read-only functions

;; Get project information
(define-read-only (get-project-info (project-id uint))
  (map-get? restoration-projects {project-id: project-id})
)

;; Get volunteer information for a project
(define-read-only (get-project-volunteer (project-id uint) (volunteer principal))
  (map-get? project-volunteers {project-id: project-id, volunteer: volunteer})
)

;; Get resource allocation information
(define-read-only (get-resource-allocation (project-id uint) (resource-type uint))
  (map-get? resource-allocations {project-id: project-id, resource-type: resource-type})
)

;; Get progress update
(define-read-only (get-progress-update (project-id uint) (update-id uint))
  (map-get? progress-updates {project-id: project-id, update-id: update-id})
)

;; Get impact monitoring data
(define-read-only (get-impact-monitoring (project-id uint) (monitoring-date uint))
  (map-get? impact-monitoring {project-id: project-id, monitoring-date: monitoring-date})
)

;; Get volunteer profile
(define-read-only (get-volunteer-profile (volunteer principal))
  (map-get? volunteer-profiles {volunteer: volunteer})
)

;; Get contract statistics
(define-read-only (get-contract-stats)
  {
    next-project-id: (var-get next-project-id),
    total-restoration-area: (var-get total-restoration-area),
    total-active-projects: (var-get total-active-projects),
    contract-owner: (var-get contract-owner)
  }
)
