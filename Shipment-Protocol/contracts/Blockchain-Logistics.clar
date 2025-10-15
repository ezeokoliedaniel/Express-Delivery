;; Decentralized Autonomous Delivery Platform Smart Contract
;; A blockchain-powered logistics coordination system enabling trustless package delivery
;; through autonomous vehicles with built-in payment escrow, real-time tracking, and
;; comprehensive fleet management capabilities

;; Error codes for contract operations
(define-constant ERR-UNAUTHORIZED-ACCESS (err u100))
(define-constant ERR-PACKAGE-NOT-FOUND (err u101))
(define-constant ERR-INVALID-STATUS-TRANSITION (err u102))
(define-constant ERR-INSUFFICIENT-PAYMENT-FUNDS (err u103))
(define-constant ERR-DUPLICATE-TRANSACTION (err u104))
(define-constant ERR-INVALID-COORDINATES (err u105))
(define-constant ERR-VEHICLE-UNAVAILABLE (err u106))
(define-constant ERR-VEHICLE-NOT-REGISTERED (err u107))
(define-constant ERR-ROUTE-NOT-FOUND (err u108))
(define-constant ERR-INVALID-CAPACITY (err u109))
(define-constant ERR-DEADLINE-EXPIRED (err u110))
(define-constant ERR-INVALID-PARAMETERS (err u111))
(define-constant ERR-AMOUNT-TOO-LARGE (err u112))
(define-constant ERR-INVALID-DIMENSIONS (err u113))

;; Package lifecycle status indicators
(define-constant status-awaiting-pickup u0)
(define-constant status-picked-up u1)
(define-constant status-in-transit u2)
(define-constant status-out-for-delivery u3)
(define-constant status-successfully-delivered u4)
(define-constant status-delivery-failed u5)
(define-constant status-order-cancelled u6)

;; Autonomous vehicle type classifications
(define-constant vehicle-class-drone u0)
(define-constant vehicle-class-truck u1)
(define-constant vehicle-class-robot u2)

;; System-wide operational constraints
(define-constant maximum-package-value u1000000000)
(define-constant maximum-weight-grams u100000)
(define-constant maximum-dimension-cm u10000)
(define-constant maximum-transaction-value u1000000000)
(define-constant maximum-analytics-metric u1000000000)

;; Core administrative state
(define-data-var platform-administrator principal tx-sender)
(define-data-var package-id-counter uint u1)
(define-data-var vehicle-id-counter uint u1)
(define-data-var route-id-counter uint u1)
(define-data-var packages-created-total uint u0)
(define-data-var successful-deliveries-total uint u0)
(define-data-var commission-rate-basis-points uint u250)

;; Comprehensive package information storage
(define-map shipment-details
  { shipment-identifier: uint }
  {
    originating-customer: principal,
    destination-customer: principal,
    collection-coordinates: { latitude: int, longitude: int },
    delivery-coordinates: { latitude: int, longitude: int },
    mass-in-grams: uint,
    physical-dimensions: { length-cm: uint, width-cm: uint, height-cm: uint },
    insured-value-stx: uint,
    transport-fee-stx: uint,
    coverage-premium-stx: uint,
    delivery-stage: uint,
    allocated-vehicle: (optional uint),
    allocated-route: (optional uint),
    timestamp-created: uint,
    deadline-for-pickup: uint,
    deadline-for-delivery: uint,
    timestamp-completed: (optional uint),
    delivery-instructions: (string-ascii 256)
  }
)

;; Autonomous vehicle fleet registry
(define-map vehicle-registry
  { vehicle-identifier: uint }
  {
    classification: uint,
    present-coordinates: { latitude: int, longitude: int },
    capacity-limit-grams: uint,
    cargo-weight-current: uint,
    power-level-percent: uint,
    availability-status: uint,
    responsible-operator: principal,
    maintenance-timestamp: uint,
    completed-trips-count: uint,
    efficiency-rating: uint
  }
)

;; Route planning and execution records
(define-map route-specifications
  { route-identifier: uint }
  {
    designated-vehicle: uint,
    shipment-sequence: (list 50 uint),
    navigation-waypoints: (list 50 { latitude: int, longitude: int }),
    aggregate-distance-meters: uint,
    projected-time-blocks: uint,
    elapsed-time-blocks: (optional uint),
    operational-cost-stx: uint,
    progress-state: uint,
    timestamp-planned: uint,
    timestamp-initiated: (optional uint),
    timestamp-finished: (optional uint)
  }
)

;; Secure payment holding mechanism
(define-map funds-in-escrow
  { shipment-identifier: uint }
  { held-amount-stx: uint, funds-disbursed: bool }
)

;; Customer profile and preferences
(define-map user-profiles
  { user-wallet: principal }
  {
    outbound-shipments: uint,
    inbound-shipments: uint,
    trustworthiness-score: uint,
    preferred-delivery-window: { earliest-hour: uint, latest-hour: uint },
    alert-settings: uint
  }
)

;; Fleet operator management data
(define-map operator-profiles
  { operator-wallet: principal }
  {
    controlled-vehicles: (list 10 uint),
    successful-trips-total: uint,
    reliability-percentage: uint,
    accumulated-revenue-stx: uint,
    operator-is-active: bool
  }
)

;; Performance metrics by date
(define-map performance-by-date
  { recorded-date-block: uint }
  {
    shipments-initiated: uint,
    shipments-finalized: uint,
    income-generated: uint,
    mean-completion-time: uint,
    completion-rate-percentage: uint
  }
)

;; Authorization: check if caller is platform administrator
(define-private (caller-is-administrator)
  (is-eq tx-sender (var-get platform-administrator))
)

;; Authorization: check if caller has stake in specified package
(define-private (caller-has-package-access (shipment-id uint))
  (match (map-get? shipment-details { shipment-identifier: shipment-id })
    shipment-data (or 
      (is-eq tx-sender (get originating-customer shipment-data))
      (is-eq tx-sender (get destination-customer shipment-data))
      (caller-is-administrator)
    )
    false
  )
)

;; Authorization: check if caller operates specified vehicle
(define-private (caller-operates-vehicle (vehicle-id uint))
  (match (map-get? vehicle-registry { vehicle-identifier: vehicle-id })
    vehicle-data (or
      (is-eq tx-sender (get responsible-operator vehicle-data))
      (caller-is-administrator)
    )
    false
  )
)

;; Validation: ensure package value within acceptable range
(define-private (value-is-acceptable (declared-value uint))
  (and (> declared-value u0) (<= declared-value maximum-package-value))
)

;; Validation: ensure weight meets system constraints
(define-private (weight-is-valid (mass-grams uint))
  (and (> mass-grams u0) (<= mass-grams maximum-weight-grams))
)

;; Validation: verify package dimensions are reasonable
(define-private (dimensions-are-valid (size-spec { length-cm: uint, width-cm: uint, height-cm: uint }))
  (and 
    (> (get length-cm size-spec) u0)
    (> (get width-cm size-spec) u0)
    (> (get height-cm size-spec) u0)
    (<= (get length-cm size-spec) maximum-dimension-cm)
    (<= (get width-cm size-spec) maximum-dimension-cm)
    (<= (get height-cm size-spec) maximum-dimension-cm)
  )
)

;; Validation: check transaction amount is within limits
(define-private (transaction-amount-valid (payment-amount uint))
  (and (> payment-amount u0) (<= payment-amount maximum-transaction-value))
)

;; Validation: verify analytics value doesn't exceed maximum
(define-private (analytics-value-valid (metric-value uint))
  (<= metric-value maximum-analytics-metric)
)

;; Validation: confirm package ID exists in system
(define-private (package-exists (shipment-id uint))
  (and (> shipment-id u0) (< shipment-id (var-get package-id-counter)))
)

;; Validation: confirm vehicle ID is registered
(define-private (vehicle-exists (vehicle-id uint))
  (and (> vehicle-id u0) (< vehicle-id (var-get vehicle-id-counter)))
)

;; Validation: confirm route ID has been created
(define-private (route-exists (route-id uint))
  (and (> route-id u0) (< route-id (var-get route-id-counter)))
)

;; Validation: verify delivery status code is valid
(define-private (status-code-valid (stage uint))
  (<= stage status-order-cancelled)
)

;; Validation: ensure recipient differs from sender
(define-private (recipient-is-different (recipient-wallet principal))
  (not (is-eq recipient-wallet tx-sender))
)

;; Validation: verify operator address is legitimate
(define-private (operator-address-valid (operator-wallet principal))
  (not (is-eq operator-wallet 'SP000000000000000000002Q6VF78))
)

;; Validation: check instruction text length constraint
(define-private (instruction-length-valid (instruction-text (string-ascii 256)))
  (<= (len instruction-text) u256)
)

;; Calculate straight-line distance between two geographic points
(define-private (compute-distance (starting-point { latitude: int, longitude: int }) (ending-point { latitude: int, longitude: int }))
  (let (
    (latitude-difference (- (get latitude ending-point) (get latitude starting-point)))
    (longitude-difference (- (get longitude ending-point) (get longitude starting-point)))
  )
    (+ (if (>= latitude-difference 0) (to-uint latitude-difference) (to-uint (- latitude-difference)))
       (if (>= longitude-difference 0) (to-uint longitude-difference) (to-uint (- longitude-difference))))
  )
)

;; Determine delivery pricing based on distance, weight, and urgency
(define-private (determine-transport-cost (distance-in-meters uint) (mass-grams uint) (priority-tier uint))
  (let (
    (distance-component (* distance-in-meters u10))
    (weight-component (* mass-grams u5))
    (priority-factor (if (> priority-tier u0) (+ u100 (* priority-tier u50)) u100))
  )
    (/ (* (+ distance-component weight-component) priority-factor) u100)
  )
)

;; Calculate insurance premium based on declared value
(define-private (determine-insurance-cost (insured-value uint))
  (/ (* insured-value u200) u10000)
)

;; Validation: verify coordinates are within acceptable bounds
(define-private (coordinates-within-bounds (location { latitude: int, longitude: int }))
  (and 
    (>= (get latitude location) -1000000)
    (<= (get latitude location) 1000000)
    (>= (get longitude location) -1000000)
    (<= (get longitude location) 1000000)
  )
)

;; Retrieve current blockchain height for timestamps
(define-private (current-block-height)
  block-height
)

;; Create new delivery order with comprehensive validation and escrow setup
(define-public (initiate-shipment 
  (recipient-wallet principal)
  (collection-location { latitude: int, longitude: int })
  (delivery-location { latitude: int, longitude: int })
  (mass-grams uint)
  (size-specification { length-cm: uint, width-cm: uint, height-cm: uint })
  (insured-value-stx uint)
  (deadline-pickup uint)
  (deadline-delivery uint)
  (delivery-instructions (string-ascii 256))
)
  (let (
    (shipment-id-new (var-get package-id-counter))
    (trip-distance (compute-distance collection-location delivery-location))
    (transport-charge (determine-transport-cost trip-distance mass-grams u0))
    (block-now (current-block-height))
  )
    ;; Validate all input parameters
    (asserts! (recipient-is-different recipient-wallet) ERR-INVALID-PARAMETERS)
    (asserts! (coordinates-within-bounds collection-location) ERR-INVALID-COORDINATES)
    (asserts! (coordinates-within-bounds delivery-location) ERR-INVALID-COORDINATES)
    (asserts! (> deadline-pickup block-now) ERR-DEADLINE-EXPIRED)
    (asserts! (> deadline-delivery deadline-pickup) ERR-DEADLINE-EXPIRED)
    (asserts! (weight-is-valid mass-grams) ERR-INVALID-CAPACITY)
    (asserts! (dimensions-are-valid size-specification) ERR-INVALID-DIMENSIONS)
    (asserts! (value-is-acceptable insured-value-stx) ERR-AMOUNT-TOO-LARGE)
    (asserts! (instruction-length-valid delivery-instructions) ERR-INVALID-PARAMETERS)
    
    (let (
      (coverage-cost (determine-insurance-cost insured-value-stx))
      (payment-total (+ transport-charge coverage-cost))
    )
      ;; Transfer funds to contract escrow
      (try! (stx-transfer? payment-total tx-sender (as-contract tx-sender)))
      
      ;; Record shipment details
      (map-set shipment-details
        { shipment-identifier: shipment-id-new }
        {
          originating-customer: tx-sender,
          destination-customer: recipient-wallet,
          collection-coordinates: collection-location,
          delivery-coordinates: delivery-location,
          mass-in-grams: mass-grams,
          physical-dimensions: size-specification,
          insured-value-stx: insured-value-stx,
          transport-fee-stx: transport-charge,
          coverage-premium-stx: coverage-cost,
          delivery-stage: status-awaiting-pickup,
          allocated-vehicle: none,
          allocated-route: none,
          timestamp-created: block-now,
          deadline-for-pickup: deadline-pickup,
          deadline-for-delivery: deadline-delivery,
          timestamp-completed: none,
          delivery-instructions: delivery-instructions
        }
      )
      
      ;; Initialize escrow entry
      (map-set funds-in-escrow
        { shipment-identifier: shipment-id-new }
        { held-amount-stx: payment-total, funds-disbursed: false }
      )
      
      ;; Update system counters
      (var-set package-id-counter (+ shipment-id-new u1))
      (var-set packages-created-total (+ (var-get packages-created-total) u1))
      
      ;; Update sender profile statistics
      (increment-sender-statistics tx-sender)
      
      (ok shipment-id-new)
    )
  )
)

;; Update shipment progress through delivery lifecycle
(define-public (advance-shipment-status (shipment-id uint) (updated-stage uint))
  (let (
    (block-now (current-block-height))
  )
    ;; Validate inputs and permissions
    (asserts! (package-exists shipment-id) ERR-INVALID-PARAMETERS)
    (asserts! (status-code-valid updated-stage) ERR-INVALID-STATUS-TRANSITION)
    
    (let (
      (shipment-data (unwrap! (map-get? shipment-details { shipment-identifier: shipment-id }) ERR-PACKAGE-NOT-FOUND))
    )
      ;; Verify caller authorization
      (asserts! (or (caller-is-administrator) 
                    (caller-has-package-access shipment-id)
                    (match (get allocated-vehicle shipment-data)
                      vehicle-id (caller-operates-vehicle vehicle-id)
                      false
                    )) ERR-UNAUTHORIZED-ACCESS)
      
      ;; Apply status update with timestamp
      (map-set shipment-details
        { shipment-identifier: shipment-id }
        (merge shipment-data {
          delivery-stage: updated-stage,
          timestamp-completed: (if (is-eq updated-stage status-successfully-delivered) 
                          (some block-now) 
                          (get timestamp-completed shipment-data))
        })
      )
      
      ;; Process delivery completion workflows
      (if (is-eq updated-stage status-successfully-delivered)
        (begin
          (try! (process-delivery-completion shipment-id))
          (var-set successful-deliveries-total (+ (var-get successful-deliveries-total) u1))
        )
        true
      )
      
      (ok true)
    )
  )
)

;; Execute payment distribution upon successful delivery
(define-private (process-delivery-completion (shipment-id uint))
  (let (
    (shipment-data (unwrap! (map-get? shipment-details { shipment-identifier: shipment-id }) ERR-PACKAGE-NOT-FOUND))
    (escrow-data (unwrap! (map-get? funds-in-escrow { shipment-identifier: shipment-id }) ERR-PACKAGE-NOT-FOUND))
    (operator-payment (get transport-fee-stx shipment-data))
    (platform-cut (/ (* operator-payment (var-get commission-rate-basis-points)) u10000))
    (driver-earnings (- operator-payment platform-cut))
  )
    (asserts! (not (get funds-disbursed escrow-data)) ERR-DUPLICATE-TRANSACTION)
    
    ;; Distribute earnings to vehicle operator
    (match (get allocated-vehicle shipment-data)
      vehicle-id 
        (match (map-get? vehicle-registry { vehicle-identifier: vehicle-id })
          vehicle-data
            (try! (as-contract (stx-transfer? driver-earnings tx-sender (get responsible-operator vehicle-data))))
          false
        )
      false
    )
    
    ;; Mark escrow as released
    (map-set funds-in-escrow
      { shipment-identifier: shipment-id }
      (merge escrow-data { funds-disbursed: true })
    )
    
    ;; Update recipient profile statistics
    (increment-recipient-statistics (get destination-customer shipment-data))
    
    (ok true)
  )
)

;; Register new autonomous vehicle in fleet
(define-public (onboard-vehicle 
  (classification uint)
  (initial-location { latitude: int, longitude: int })
  (capacity-grams uint)
  (operator-wallet principal)
)
  (let (
    (vehicle-id-new (var-get vehicle-id-counter))
    (block-now (current-block-height))
  )
    ;; Validate registration parameters
    (asserts! (caller-is-administrator) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (coordinates-within-bounds initial-location) ERR-INVALID-COORDINATES)
    (asserts! (<= classification vehicle-class-robot) ERR-INVALID-STATUS-TRANSITION)
    (asserts! (> capacity-grams u0) ERR-INVALID-CAPACITY)
    (asserts! (operator-address-valid operator-wallet) ERR-INVALID-PARAMETERS)
    
    ;; Create vehicle record
    (map-set vehicle-registry
      { vehicle-identifier: vehicle-id-new }
      {
        classification: classification,
        present-coordinates: initial-location,
        capacity-limit-grams: capacity-grams,
        cargo-weight-current: u0,
        power-level-percent: u100,
        availability-status: u0,
        responsible-operator: operator-wallet,
        maintenance-timestamp: block-now,
        completed-trips-count: u0,
        efficiency-rating: u100
      }
    )
    
    ;; Update operator vehicle list
    (associate-vehicle-with-operator operator-wallet vehicle-id-new)
    
    (var-set vehicle-id-counter (+ vehicle-id-new u1))
    (ok vehicle-id-new)
  )
)

;; Update real-time vehicle location
(define-public (update-vehicle-coordinates (vehicle-id uint) (updated-location { latitude: int, longitude: int }))
  (begin
    ;; Validate operation parameters
    (asserts! (vehicle-exists vehicle-id) ERR-INVALID-PARAMETERS)
    (asserts! (caller-operates-vehicle vehicle-id) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (coordinates-within-bounds updated-location) ERR-INVALID-COORDINATES)
    
    (let (
      (vehicle-data (unwrap! (map-get? vehicle-registry { vehicle-identifier: vehicle-id }) ERR-VEHICLE-NOT-REGISTERED))
    )
      (map-set vehicle-registry
        { vehicle-identifier: vehicle-id }
        (merge vehicle-data { present-coordinates: updated-location })
      )
      
      (ok true)
    )
  )
)

;; Modify vehicle operational state and battery level
(define-public (modify-vehicle-state (vehicle-id uint) (updated-status uint) (power-percentage uint))
  (begin
    ;; Validate update parameters
    (asserts! (vehicle-exists vehicle-id) ERR-INVALID-PARAMETERS)
    (asserts! (caller-operates-vehicle vehicle-id) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (<= updated-status u3) ERR-INVALID-STATUS-TRANSITION)
    (asserts! (<= power-percentage u100) ERR-INVALID-STATUS-TRANSITION)
    
    (let (
      (vehicle-data (unwrap! (map-get? vehicle-registry { vehicle-identifier: vehicle-id }) ERR-VEHICLE-NOT-REGISTERED))
    )
      (map-set vehicle-registry
        { vehicle-identifier: vehicle-id }
        (merge vehicle-data { 
          availability-status: updated-status,
          power-level-percent: power-percentage
        })
      )
      
      (ok true)
    )
  )
)

;; Associate package with route assignment
(define-private (link-package-to-route (shipment-id uint))
  (match (map-get? shipment-details { shipment-identifier: shipment-id })
    shipment-data
      (map-set shipment-details
        { shipment-identifier: shipment-id }
        (merge shipment-data { allocated-route: (some (- (var-get route-id-counter) u1)) })
      )
    false
  )
)

;; Establish optimized delivery route for vehicle
(define-public (establish-delivery-route 
  (designated-vehicle uint)
  (shipment-sequence (list 50 uint))
  (navigation-waypoints (list 50 { latitude: int, longitude: int }))
)
  (let (
    (route-id-new (var-get route-id-counter))
    (block-now (current-block-height))
  )
    ;; Validate route creation parameters
    (asserts! (vehicle-exists designated-vehicle) ERR-INVALID-PARAMETERS)
    (asserts! (caller-operates-vehicle designated-vehicle) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (> (len shipment-sequence) u0) ERR-INVALID-STATUS-TRANSITION)
    (asserts! (fold verify-waypoint-validity navigation-waypoints true) ERR-INVALID-COORDINATES)
    
    (let (
      (vehicle-data (unwrap! (map-get? vehicle-registry { vehicle-identifier: designated-vehicle }) ERR-VEHICLE-NOT-REGISTERED))
      (total-distance (compute-route-distance navigation-waypoints))
      (time-estimate (/ total-distance u50))
      (operating-expense (* total-distance u5))
    )
      (asserts! (is-eq (get availability-status vehicle-data) u0) ERR-VEHICLE-UNAVAILABLE)
      
      ;; Create route record
      (map-set route-specifications
        { route-identifier: route-id-new }
        {
          designated-vehicle: designated-vehicle,
          shipment-sequence: shipment-sequence,
          navigation-waypoints: navigation-waypoints,
          aggregate-distance-meters: total-distance,
          projected-time-blocks: time-estimate,
          elapsed-time-blocks: none,
          operational-cost-stx: operating-expense,
          progress-state: u0,
          timestamp-planned: block-now,
          timestamp-initiated: none,
          timestamp-finished: none
        }
      )
      
      ;; Increment route counter
      (var-set route-id-counter (+ route-id-new u1))
      
      ;; Link packages to route
      (map link-package-to-route shipment-sequence)
      
      ;; Mark vehicle as busy
      (map-set vehicle-registry
        { vehicle-identifier: designated-vehicle }
        (merge vehicle-data { availability-status: u1 })
      )
      
      (ok route-id-new)
    )
  )
)

;; Verify waypoint coordinates are valid
(define-private (verify-waypoint-validity (waypoint { latitude: int, longitude: int }) (accumulator bool))
  (and accumulator (coordinates-within-bounds waypoint))
)

;; Calculate total route distance from waypoints
(define-private (compute-route-distance (navigation-waypoints (list 50 { latitude: int, longitude: int })))
  (get cumulative-distance (fold accumulate-segment-distances navigation-waypoints { prior-waypoint: none, cumulative-distance: u0 }))
)

;; Accumulate distances between consecutive waypoints
(define-private (accumulate-segment-distances 
  (waypoint { latitude: int, longitude: int }) 
  (state { prior-waypoint: (optional { latitude: int, longitude: int }), cumulative-distance: uint })
)
  (match (get prior-waypoint state)
    previous-location {
      prior-waypoint: (some waypoint),
      cumulative-distance: (+ (get cumulative-distance state) (compute-distance previous-location waypoint))
    }
    {
      prior-waypoint: (some waypoint),
      cumulative-distance: (get cumulative-distance state)
    }
  )
)

;; Begin active route execution
(define-public (commence-route (route-id uint))
  (let (
    (block-now (current-block-height))
  )
    ;; Validate route commencement
    (asserts! (route-exists route-id) ERR-INVALID-PARAMETERS)
    
    (let (
      (route-data (unwrap! (map-get? route-specifications { route-identifier: route-id }) ERR-ROUTE-NOT-FOUND))
    )
      (asserts! (caller-operates-vehicle (get designated-vehicle route-data)) ERR-UNAUTHORIZED-ACCESS)
      (asserts! (is-eq (get progress-state route-data) u0) ERR-INVALID-STATUS-TRANSITION)
      
      ;; Activate route
      (map-set route-specifications
        { route-identifier: route-id }
        (merge route-data {
          progress-state: u1,
          timestamp-initiated: (some block-now)
        })
      )
      
      ;; Update all packages to picked up status
      (map transition-to-picked-up (get shipment-sequence route-data))
      
      (ok true)
    )
  )
)

;; Transition package to picked up state
(define-private (transition-to-picked-up (shipment-id uint))
  (match (map-get? shipment-details { shipment-identifier: shipment-id })
    shipment-data
      (map-set shipment-details
        { shipment-identifier: shipment-id }
        (merge shipment-data { delivery-stage: status-picked-up })
      )
    false
  )
)

;; Increment sender's package count
(define-private (increment-sender-statistics (user-wallet principal))
  (let (
    (profile-current (default-to 
      { outbound-shipments: u0, inbound-shipments: u0, trustworthiness-score: u100, 
        preferred-delivery-window: { earliest-hour: u9, latest-hour: u17 }, alert-settings: u7 }
      (map-get? user-profiles { user-wallet: user-wallet })
    ))
  )
    (map-set user-profiles
      { user-wallet: user-wallet }
      (merge profile-current { 
        outbound-shipments: (+ (get outbound-shipments profile-current) u1)
      })
    )
  )
)

;; Increment recipient's package count
(define-private (increment-recipient-statistics (user-wallet principal))
  (let (
    (profile-current (default-to 
      { outbound-shipments: u0, inbound-shipments: u0, trustworthiness-score: u100, 
        preferred-delivery-window: { earliest-hour: u9, latest-hour: u17 }, alert-settings: u7 }
      (map-get? user-profiles { user-wallet: user-wallet })
    ))
  )
    (map-set user-profiles
      { user-wallet: user-wallet }
      (merge profile-current { 
        inbound-shipments: (+ (get inbound-shipments profile-current) u1)
      })
    )
  )
)

;; Associate vehicle with operator profile
(define-private (associate-vehicle-with-operator (operator-wallet principal) (vehicle-id uint))
  (let (
    (profile-current (default-to 
      { controlled-vehicles: (list), successful-trips-total: u0, reliability-percentage: u100, accumulated-revenue-stx: u0, operator-is-active: true }
      (map-get? operator-profiles { operator-wallet: operator-wallet })
    ))
  )
    (match (as-max-len? (append (get controlled-vehicles profile-current) vehicle-id) u10)
      vehicle-list-updated
        (begin
          (map-set operator-profiles
            { operator-wallet: operator-wallet }
            (merge profile-current { controlled-vehicles: vehicle-list-updated })
          )
          true
        )
      false
    )
  )
)

;; Query shipment information
(define-read-only (retrieve-shipment-data (shipment-id uint))
  (map-get? shipment-details { shipment-identifier: shipment-id })
)

;; Query vehicle information
(define-read-only (retrieve-vehicle-data (vehicle-id uint))
  (map-get? vehicle-registry { vehicle-identifier: vehicle-id })
)

;; Query route information
(define-read-only (retrieve-route-data (route-id uint))
  (map-get? route-specifications { route-identifier: route-id })
)

;; Query customer profile
(define-read-only (retrieve-user-profile (user-wallet principal))
  (map-get? user-profiles { user-wallet: user-wallet })
)

;; Query operator profile
(define-read-only (retrieve-operator-profile (operator-wallet principal))
  (map-get? operator-profiles { operator-wallet: operator-wallet })
)

;; Query escrow payment status
(define-read-only (retrieve-escrow-status (shipment-id uint))
  (map-get? funds-in-escrow { shipment-identifier: shipment-id })
)

;; Retrieve comprehensive platform statistics
(define-read-only (retrieve-platform-metrics)
  {
    total-packages-processed: (var-get packages-created-total),
    deliveries-completed: (var-get successful-deliveries-total),
    platform-success-rate: (if (> (var-get packages-created-total) u0)
                    (/ (* (var-get successful-deliveries-total) u100) (var-get packages-created-total))
                    u0),
    next-package-id: (var-get package-id-counter),
    next-vehicle-id: (var-get vehicle-id-counter),
    next-route-id: (var-get route-id-counter)
  }
)

;; Calculate estimated delivery cost for planning
(define-read-only (calculate-delivery-estimate 
  (collection-location { latitude: int, longitude: int })
  (delivery-location { latitude: int, longitude: int })
  (mass-grams uint)
  (priority-tier uint)
)
  (let (
    (distance-calculated (compute-distance collection-location delivery-location))
  )
    (determine-transport-cost distance-calculated mass-grams priority-tier)
  )
)

;; Administrative function to adjust platform commission
(define-public (adjust-commission-rate (updated-rate-basis-points uint))
  (begin
    (asserts! (caller-is-administrator) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (<= updated-rate-basis-points u1000) ERR-INVALID-STATUS-TRANSITION)
    (var-set commission-rate-basis-points updated-rate-basis-points)
    (ok true)
  )
)

;; Emergency cancellation of active route
(define-public (cancel-route-emergency (route-id uint))
  (begin
    ;; Validate cancellation authority
    (asserts! (route-exists route-id) ERR-INVALID-PARAMETERS)
    (asserts! (caller-is-administrator) ERR-UNAUTHORIZED-ACCESS)
    
    (let (
      (route-data (unwrap! (map-get? route-specifications { route-identifier: route-id }) ERR-ROUTE-NOT-FOUND))
    )
      ;; Mark route as cancelled
      (map-set route-specifications
        { route-identifier: route-id }
        (merge route-data { progress-state: u3 })
      )
      
      ;; Release vehicle to available status
      (match (map-get? vehicle-registry { vehicle-identifier: (get designated-vehicle route-data) })
        vehicle-data
          (map-set vehicle-registry
            { vehicle-identifier: (get designated-vehicle route-data) }
            (merge vehicle-data { availability-status: u0 })
          )
        false
      )
      
      (ok true)
    )
  )
)

;; Withdraw accumulated platform revenue
(define-public (extract-platform-revenue (withdrawal-amount uint))
  (begin
    ;; Validate withdrawal authorization
    (asserts! (caller-is-administrator) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (transaction-amount-valid withdrawal-amount) ERR-INVALID-PARAMETERS)
    
    (try! (as-contract (stx-transfer? withdrawal-amount tx-sender (var-get platform-administrator))))
    (ok true)
  )
)

;; Process emergency refund for problematic delivery
(define-public (issue-emergency-refund (shipment-id uint))
  (begin
    ;; Validate refund conditions
    (asserts! (package-exists shipment-id) ERR-INVALID-PARAMETERS)
    (asserts! (caller-is-administrator) ERR-UNAUTHORIZED-ACCESS)
    
    (let (
      (shipment-data (unwrap! (map-get? shipment-details { shipment-identifier: shipment-id }) ERR-PACKAGE-NOT-FOUND))
      (escrow-data (unwrap! (map-get? funds-in-escrow { shipment-identifier: shipment-id }) ERR-PACKAGE-NOT-FOUND))
    )
      (asserts! (not (get funds-disbursed escrow-data)) ERR-DUPLICATE-TRANSACTION)
      
      ;; Return funds to original sender
      (try! (as-contract (stx-transfer? (get held-amount-stx escrow-data) tx-sender (get originating-customer shipment-data))))
      
      ;; Update escrow status
      (map-set funds-in-escrow
        { shipment-identifier: shipment-id }
        (merge escrow-data { funds-disbursed: true })
      )
      
      ;; Mark order as cancelled
      (map-set shipment-details
        { shipment-identifier: shipment-id }
        (merge shipment-data { delivery-stage: status-order-cancelled })
      )
      
      (ok true)
    )
  )
)

;; Schedule vehicle for maintenance period
(define-public (initiate-vehicle-maintenance (vehicle-id uint))
  (let (
    (block-now (current-block-height))
  )
    ;; Validate maintenance scheduling
    (asserts! (vehicle-exists vehicle-id) ERR-INVALID-PARAMETERS)
    (asserts! (caller-operates-vehicle vehicle-id) ERR-UNAUTHORIZED-ACCESS)
    
    (let (
      (vehicle-data (unwrap! (map-get? vehicle-registry { vehicle-identifier: vehicle-id }) ERR-VEHICLE-NOT-REGISTERED))
    )
      ;; Set vehicle to maintenance mode
      (map-set vehicle-registry
        { vehicle-identifier: vehicle-id }
        (merge vehicle-data { 
          availability-status: u2,
          maintenance-timestamp: block-now
        })
      )
      
      (ok true)
    )
  )
)

;; Complete maintenance and return vehicle to service
(define-public (finalize-vehicle-maintenance (vehicle-id uint))
  (begin
    ;; Validate maintenance completion
    (asserts! (vehicle-exists vehicle-id) ERR-INVALID-PARAMETERS)
    (asserts! (caller-operates-vehicle vehicle-id) ERR-UNAUTHORIZED-ACCESS)
    
    (let (
      (vehicle-data (unwrap! (map-get? vehicle-registry { vehicle-identifier: vehicle-id }) ERR-VEHICLE-NOT-REGISTERED))
    )
      (asserts! (is-eq (get availability-status vehicle-data) u2) ERR-INVALID-STATUS-TRANSITION)
      
      ;; Restore vehicle to available status
      (map-set vehicle-registry
        { vehicle-identifier: vehicle-id }
        (merge vehicle-data { 
          availability-status: u0,
          power-level-percent: u100
        })
      )
      
      (ok true)
    )
  )
)

;; Batch update multiple vehicle positions efficiently
(define-public (batch-coordinate-updates 
  (location-updates (list 10 { vehicle-id: uint, coordinates: { latitude: int, longitude: int } }))
)
  (begin
    (asserts! (> (len location-updates) u0) ERR-INVALID-PARAMETERS)
    (fold apply-location-update location-updates (ok true))
  )
)

;; Apply individual position update in batch operation
(define-private (apply-location-update 
  (update-entry { vehicle-id: uint, coordinates: { latitude: int, longitude: int } })
  (prior-result (response bool uint))
)
  (match prior-result
    success (update-vehicle-coordinates (get vehicle-id update-entry) (get coordinates update-entry))
    error prior-result
  )
)

;; Record daily performance metrics for analytics
(define-public (log-daily-metrics 
  (recorded-date uint)
  (shipments-initiated uint)
  (shipments-finalized uint)
  (income-generated uint)
  (mean-completion-time uint)
)
  (begin
    ;; Validate metric recording authorization
    (asserts! (caller-is-administrator) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (> recorded-date u0) ERR-INVALID-PARAMETERS)
    (asserts! (analytics-value-valid shipments-initiated) ERR-AMOUNT-TOO-LARGE)
    (asserts! (analytics-value-valid shipments-finalized) ERR-AMOUNT-TOO-LARGE)
    (asserts! (analytics-value-valid income-generated) ERR-AMOUNT-TOO-LARGE)
    (asserts! (analytics-value-valid mean-completion-time) ERR-AMOUNT-TOO-LARGE)
    
    (let (
      (completion-rate (if (> shipments-initiated u0) (/ (* shipments-finalized u100) shipments-initiated) u0))
    )
      ;; Store daily analytics
      (map-set performance-by-date
        { recorded-date-block: recorded-date }
        {
          shipments-initiated: shipments-initiated,
          shipments-finalized: shipments-finalized,
          income-generated: income-generated,
          mean-completion-time: mean-completion-time,
          completion-rate-percentage: completion-rate
        }
      )
      
      (ok true)
    )
  )
)

;; Retrieve daily performance data
(define-read-only (retrieve-daily-metrics (recorded-date uint))
  (map-get? performance-by-date { recorded-date-block: recorded-date })
)

;; Calculate comprehensive system-wide metrics
(define-read-only (compute-aggregate-metrics)
  (let (
    (packages-total (var-get packages-created-total))
    (deliveries-completed (var-get successful-deliveries-total))
  )
    {
      total-platform-packages: packages-total,
      total-completed-deliveries: deliveries-completed,
      overall-success-percentage: (if (> packages-total u0)
                           (/ (* deliveries-completed u100) packages-total)
                           u0),
      platform-fee-rate: (var-get commission-rate-basis-points),
      registered-vehicle-count: (- (var-get vehicle-id-counter) u1),
      active-route-count: (- (var-get route-id-counter) u1)
    }
  )
)

;; Update customer delivery preferences
(define-public (configure-delivery-preferences 
  (window-preference { earliest-hour: uint, latest-hour: uint })
  (alert-configuration uint)
)
  (let (
    (profile-current (default-to 
      { outbound-shipments: u0, inbound-shipments: u0, trustworthiness-score: u100, 
        preferred-delivery-window: { earliest-hour: u9, latest-hour: u17 }, alert-settings: u7 }
      (map-get? user-profiles { user-wallet: tx-sender })
    ))
  )
    ;; Validate time window configuration
    (asserts! (<= (get earliest-hour window-preference) u23) ERR-INVALID-PARAMETERS)
    (asserts! (<= (get latest-hour window-preference) u23) ERR-INVALID-PARAMETERS)
    (asserts! (< (get earliest-hour window-preference) (get latest-hour window-preference)) ERR-INVALID-PARAMETERS)
    
    ;; Update user preferences
    (map-set user-profiles
      { user-wallet: tx-sender }
      (merge profile-current {
        preferred-delivery-window: window-preference,
        alert-settings: alert-configuration
      })
    )
    
    (ok true)
  )
)

;; Finalize route execution and update performance metrics
(define-public (conclude-delivery-route (route-id uint))
  (let (
    (block-now (current-block-height))
  )
    ;; Validate route conclusion
    (asserts! (route-exists route-id) ERR-INVALID-PARAMETERS)
    
    (let (
      (route-data (unwrap! (map-get? route-specifications { route-identifier: route-id }) ERR-ROUTE-NOT-FOUND))
    )
      (asserts! (caller-operates-vehicle (get designated-vehicle route-data)) ERR-UNAUTHORIZED-ACCESS)
      (asserts! (is-eq (get progress-state route-data) u1) ERR-INVALID-STATUS-TRANSITION)
      
      ;; Calculate elapsed time
      (let (
        (time-elapsed (match (get timestamp-initiated route-data)
          start-time (- block-now start-time)
          u0
        ))
      )
        ;; Mark route as completed
        (map-set route-specifications
          { route-identifier: route-id }
          (merge route-data {
            progress-state: u2,
            timestamp-finished: (some block-now),
            elapsed-time-blocks: (some time-elapsed)
          })
        )
        
        ;; Update vehicle availability and statistics
        (match (map-get? vehicle-registry { vehicle-identifier: (get designated-vehicle route-data) })
          vehicle-data
            (map-set vehicle-registry
              { vehicle-identifier: (get designated-vehicle route-data) }
              (merge vehicle-data { 
                availability-status: u0,
                completed-trips-count: (+ (get completed-trips-count vehicle-data) (len (get shipment-sequence route-data)))
              })
            )
          false
        )
        
        (ok true)
      )
    )
  )
)

;; Query vehicles within geographic area
(define-read-only (find-vehicles-in-region 
  (region-center { latitude: int, longitude: int })
  (radius-meters uint)
)
  {
    search-center: region-center,
    search-radius: radius-meters,
    total-registered-vehicles: (- (var-get vehicle-id-counter) u1)
  }
)

;; Check if vehicle is available in specified area
(define-read-only (verify-vehicle-availability 
  (vehicle-id uint)
  (region-center { latitude: int, longitude: int })
  (radius-meters uint)
)
  (match (map-get? vehicle-registry { vehicle-identifier: vehicle-id })
    vehicle-data
      (and 
        (is-eq (get availability-status vehicle-data) u0)
        (<= (compute-distance (get present-coordinates vehicle-data) region-center) radius-meters)
      )
    false
  )
)

;; Get summary of packages by delivery status
(define-read-only (summarize-packages-by-status (target-stage uint))
  {
    target-status: target-stage,
    total-packages-in-system: (- (var-get package-id-counter) u1)
  }
)

;; Check if package matches specified status
(define-read-only (verify-package-status (shipment-id uint) (target-stage uint))
  (match (map-get? shipment-details { shipment-identifier: shipment-id })
    shipment-data (is-eq (get delivery-stage shipment-data) target-stage)
    false
  )
)

;; Get customer's package activity summary
(define-read-only (summarize-customer-activity (user-wallet principal))
  {
    customer: user-wallet,
    total-system-packages: (- (var-get package-id-counter) u1)
  }
)

;; Verify if customer is sender of package
(define-read-only (confirm-package-sender (shipment-id uint) (user-wallet principal))
  (match (map-get? shipment-details { shipment-identifier: shipment-id })
    shipment-data (is-eq (get originating-customer shipment-data) user-wallet)
    false
  )
)

;; Verify if customer is recipient of package
(define-read-only (confirm-package-recipient (shipment-id uint) (user-wallet principal))
  (match (map-get? shipment-details { shipment-identifier: shipment-id })
    shipment-data (is-eq (get destination-customer shipment-data) user-wallet)
    false
  )
)