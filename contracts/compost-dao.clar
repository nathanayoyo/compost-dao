;; CompostDAO - Blockchain Composting DAO
;; A decentralized system for coordinating community compost hubs

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-amount (err u104))
(define-constant err-hub-inactive (err u105))
(define-constant err-already-voted (err u106))
(define-constant err-proposal-ended (err u107))
(define-constant err-proposal-active (err u108))
(define-constant err-insufficient-quorum (err u109))
(define-constant err-not-member (err u110))
(define-constant err-capacity-exceeded (err u111))

;; Data Variables
(define-data-var hub-counter uint u0)
(define-data-var member-counter uint u0)
(define-data-var proposal-counter uint u0)
(define-data-var contribution-counter uint u0)
(define-data-var total-waste-processed uint u0)
(define-data-var total-compost-produced uint u0)
(define-data-var voting-period uint u10080) ;; ~7 days in blocks
(define-data-var quorum-percentage uint u20) ;; 20% quorum requirement

;; Data Maps
(define-map hubs
  { hub-id: uint }
  {
    name: (string-ascii 100),
    location: (string-ascii 200),
    operator: principal,
    capacity: uint,
    waste-processed: uint,
    compost-produced: uint,
    active: bool,
    created-at: uint,
    member-count: uint
  }
)

(define-map members
  { member-address: principal }
  {
    name: (string-ascii 100),
    joined-at: uint,
    total-contributions: uint,
    reputation-score: uint,
    active: bool,
    hub-memberships: uint
  }
)

(define-map proposals
  { proposal-id: uint }
  {
    title: (string-ascii 100),
    description: (string-ascii 500),
    proposer: principal,
    hub-id: uint,
    created-at: uint,
    ends-at: uint,
    yes-votes: uint,
    no-votes: uint,
    executed: bool,
    passed: bool
  }
)

(define-map votes
  { proposal-id: uint, voter: principal }
  { vote: bool, voted-at: uint }
)

(define-map contributions
  { contribution-id: uint }
  {
    member: principal,
    hub-id: uint,
    amount: uint,
    contribution-type: (string-ascii 50),
    timestamp: uint,
    verified: bool
  }
)

(define-map hub-members
  { hub-id: uint, member: principal }
  { joined-at: uint, active: bool }
)

;; Private Functions

(define-private (is-member (account principal))
  (match (map-get? members { member-address: account })
    member (get active member)
    false
  )
)

(define-private (is-hub-active (hub-id uint))
  (match (map-get? hubs { hub-id: hub-id })
    hub (get active hub)
    false
  )
)

(define-private (calculate-reputation (contribution-count uint))
  (if (>= contribution-count u100)
    u5
    (if (>= contribution-count u50)
      u4
      (if (>= contribution-count u25)
        u3
        (if (>= contribution-count u10)
          u2
          u1
        )
      )
    )
  )
)

;; Public Functions - Hub Management

(define-public (register-hub (name (string-ascii 100)) (location (string-ascii 200)) (capacity uint))
  (let
    (
      (new-hub-id (+ (var-get hub-counter) u1))
      (current-block stacks-block-height)
    )
    (asserts! (is-member tx-sender) err-not-member)
    (asserts! (> capacity u0) err-invalid-amount)
    
    (map-set hubs
      { hub-id: new-hub-id }
      {
        name: name,
        location: location,
        operator: tx-sender,
        capacity: capacity,
        waste-processed: u0,
        compost-produced: u0,
        active: true,
        created-at: current-block,
        member-count: u0
      }
    )
    
    (var-set hub-counter new-hub-id)
    (ok new-hub-id)
  )
)

(define-public (update-hub-status (hub-id uint) (active bool))
  (let
    (
      (hub (unwrap! (map-get? hubs { hub-id: hub-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get operator hub)) err-unauthorized)
    
    (map-set hubs
      { hub-id: hub-id }
      (merge hub { active: active })
    )
    (ok true)
  )
)

(define-public (update-hub-capacity (hub-id uint) (new-capacity uint))
  (let
    (
      (hub (unwrap! (map-get? hubs { hub-id: hub-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get operator hub)) err-unauthorized)
    (asserts! (> new-capacity u0) err-invalid-amount)
    
    (map-set hubs
      { hub-id: hub-id }
      (merge hub { capacity: new-capacity })
    )
    (ok true)
  )
)

;; Public Functions - Member Management

(define-public (register-member (name (string-ascii 100)))
  (let
    (
      (current-block stacks-block-height)
    )
    (asserts! (is-none (map-get? members { member-address: tx-sender })) err-already-exists)
    
    (map-set members
      { member-address: tx-sender }
      {
        name: name,
        joined-at: current-block,
        total-contributions: u0,
        reputation-score: u1,
        active: true,
        hub-memberships: u0
      }
    )
    
    (var-set member-counter (+ (var-get member-counter) u1))
    (ok true)
  )
)

(define-public (join-hub (hub-id uint))
  (let
    (
      (hub (unwrap! (map-get? hubs { hub-id: hub-id }) err-not-found))
      (member (unwrap! (map-get? members { member-address: tx-sender }) err-not-member))
      (current-block stacks-block-height)
    )
    (asserts! (get active hub) err-hub-inactive)
    (asserts! (is-none (map-get? hub-members { hub-id: hub-id, member: tx-sender })) err-already-exists)
    
    (map-set hub-members
      { hub-id: hub-id, member: tx-sender }
      { joined-at: current-block, active: true }
    )
    
    (map-set members
      { member-address: tx-sender }
      (merge member { hub-memberships: (+ (get hub-memberships member) u1) })
    )
    
    (map-set hubs
      { hub-id: hub-id }
      (merge hub { member-count: (+ (get member-count hub) u1) })
    )
    
    (ok true)
  )
)

(define-public (leave-hub (hub-id uint))
  (let
    (
      (hub (unwrap! (map-get? hubs { hub-id: hub-id }) err-not-found))
      (member (unwrap! (map-get? members { member-address: tx-sender }) err-not-member))
      (hub-membership (unwrap! (map-get? hub-members { hub-id: hub-id, member: tx-sender }) err-not-found))
    )
    (map-set hub-members
      { hub-id: hub-id, member: tx-sender }
      (merge hub-membership { active: false })
    )
    
    (map-set members
      { member-address: tx-sender }
      (merge member { hub-memberships: (- (get hub-memberships member) u1) })
    )
    
    (map-set hubs
      { hub-id: hub-id }
      (merge hub { member-count: (- (get member-count hub) u1) })
    )
    
    (ok true)
  )
)

;; Public Functions - Contributions

(define-public (record-contribution (hub-id uint) (amount uint) (contribution-type (string-ascii 50)))
  (let
    (
      (hub (unwrap! (map-get? hubs { hub-id: hub-id }) err-not-found))
      (member (unwrap! (map-get? members { member-address: tx-sender }) err-not-member))
      (new-contribution-id (+ (var-get contribution-counter) u1))
      (current-block stacks-block-height)
      (new-waste-total (+ (get waste-processed hub) amount))
    )
    (asserts! (is-hub-active hub-id) err-hub-inactive)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (<= new-waste-total (get capacity hub)) err-capacity-exceeded)
    
    (map-set contributions
      { contribution-id: new-contribution-id }
      {
        member: tx-sender,
        hub-id: hub-id,
        amount: amount,
        contribution-type: contribution-type,
        timestamp: current-block,
        verified: true
      }
    )
    
    (let
      (
        (new-total-contributions (+ (get total-contributions member) amount))
        (new-reputation (calculate-reputation new-total-contributions))
      )
      (map-set members
        { member-address: tx-sender }
        (merge member {
          total-contributions: new-total-contributions,
          reputation-score: new-reputation
        })
      )
    )
    
    (map-set hubs
      { hub-id: hub-id }
      (merge hub { waste-processed: new-waste-total })
    )
    
    (var-set contribution-counter new-contribution-id)
    (var-set total-waste-processed (+ (var-get total-waste-processed) amount))
    
    (ok new-contribution-id)
  )
)

(define-public (record-compost-production (hub-id uint) (amount uint))
  (let
    (
      (hub (unwrap! (map-get? hubs { hub-id: hub-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get operator hub)) err-unauthorized)
    (asserts! (> amount u0) err-invalid-amount)
    
    (map-set hubs
      { hub-id: hub-id }
      (merge hub { compost-produced: (+ (get compost-produced hub) amount) })
    )
    
    (var-set total-compost-produced (+ (var-get total-compost-produced) amount))
    (ok true)
  )
)

;; Public Functions - Governance

(define-public (create-proposal (title (string-ascii 100)) (description (string-ascii 500)) (hub-id uint))
  (let
    (
      (new-proposal-id (+ (var-get proposal-counter) u1))
      (current-block stacks-block-height)
      (end-block (+ current-block (var-get voting-period)))
    )
    (asserts! (is-member tx-sender) err-not-member)
    (unwrap! (map-get? hubs { hub-id: hub-id }) err-not-found)
    
    (map-set proposals
      { proposal-id: new-proposal-id }
      {
        title: title,
        description: description,
        proposer: tx-sender,
        hub-id: hub-id,
        created-at: current-block,
        ends-at: end-block,
        yes-votes: u0,
        no-votes: u0,
        executed: false,
        passed: false
      }
    )
    
    (var-set proposal-counter new-proposal-id)
    (ok new-proposal-id)
  )
)

(define-public (vote-on-proposal (proposal-id uint) (vote bool))
  (let
    (
      (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) err-not-found))
      (current-block stacks-block-height)
    )
    (asserts! (is-member tx-sender) err-not-member)
    (asserts! (is-none (map-get? votes { proposal-id: proposal-id, voter: tx-sender })) err-already-voted)
    (asserts! (<= current-block (get ends-at proposal)) err-proposal-ended)
    
    (map-set votes
      { proposal-id: proposal-id, voter: tx-sender }
      { vote: vote, voted-at: current-block }
    )
    
    (let
      (
        (new-yes-votes (if vote (+ (get yes-votes proposal) u1) (get yes-votes proposal)))
        (new-no-votes (if vote (get no-votes proposal) (+ (get no-votes proposal) u1)))
      )
      (map-set proposals
        { proposal-id: proposal-id }
        (merge proposal {
          yes-votes: new-yes-votes,
          no-votes: new-no-votes
        })
      )
    )
    
    (ok true)
  )
)

(define-public (execute-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) err-not-found))
      (current-block stacks-block-height)
      (total-votes (+ (get yes-votes proposal) (get no-votes proposal)))
      (total-members (var-get member-counter))
      (required-quorum (/ (* total-members (var-get quorum-percentage)) u100))
    )
    (asserts! (is-member tx-sender) err-not-member)
    (asserts! (not (get executed proposal)) err-already-exists)
    (asserts! (> current-block (get ends-at proposal)) err-proposal-active)
    (asserts! (>= total-votes required-quorum) err-insufficient-quorum)
    
    (let
      (
        (passed (> (get yes-votes proposal) (get no-votes proposal)))
      )
      (map-set proposals
        { proposal-id: proposal-id }
        (merge proposal {
          executed: true,
          passed: passed
        })
      )
      
      (ok passed)
    )
  )
)

;; Read Only Functions

(define-read-only (get-hub (hub-id uint))
  (ok (map-get? hubs { hub-id: hub-id }))
)

(define-read-only (get-member (member-address principal))
  (ok (map-get? members { member-address: member-address }))
)

(define-read-only (get-proposal (proposal-id uint))
  (ok (map-get? proposals { proposal-id: proposal-id }))
)

(define-read-only (get-contribution (contribution-id uint))
  (ok (map-get? contributions { contribution-id: contribution-id }))
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
  (ok (map-get? votes { proposal-id: proposal-id, voter: voter }))
)

(define-read-only (get-hub-membership (hub-id uint) (member principal))
  (ok (map-get? hub-members { hub-id: hub-id, member: member }))
)

(define-read-only (get-total-hubs)
  (ok (var-get hub-counter))
)

(define-read-only (get-total-members)
  (ok (var-get member-counter))
)

(define-read-only (get-total-proposals)
  (ok (var-get proposal-counter))
)

(define-read-only (get-total-contributions)
  (ok (var-get contribution-counter))
)

(define-read-only (get-total-waste-processed)
  (ok (var-get total-waste-processed))
)

(define-read-only (get-total-compost-produced)
  (ok (var-get total-compost-produced))
)

(define-read-only (get-voting-period)
  (ok (var-get voting-period))
)

(define-read-only (get-quorum-percentage)
  (ok (var-get quorum-percentage))
)

;; Admin Functions

(define-public (set-voting-period (new-period uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> new-period u0) err-invalid-amount)
    (var-set voting-period new-period)
    (ok true)
  )
)

(define-public (set-quorum-percentage (new-percentage uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (and (> new-percentage u0) (<= new-percentage u100)) err-invalid-amount)
    (var-set quorum-percentage new-percentage)
    (ok true)
  )
)

