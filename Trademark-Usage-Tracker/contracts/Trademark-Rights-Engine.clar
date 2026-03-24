;; trademark-registry-protocol
;; A decentralized on-chain protocol for trademark registration, license issuance, usage tracking,
;; ownership transfers, and dispute filing - with fee-based access control, block-height validity
;; enforcement, and per-trademark revenue accounting.

(define-constant platform-admin tx-sender)
(define-constant ERR-UNAUTHORIZED (err u100))
(define-constant ERR-NOT-FOUND (err u101))
(define-constant ERR-EXPIRED (err u103))
(define-constant ERR-INVALID-PARAMS (err u104))
(define-constant ERR-INVALID-STATE (err u107))
(define-constant ERR-LICENSE-REQUIRED (err u108))

(define-constant status-active u1)
(define-constant status-transferred u4)

(define-data-var next-trademark-id uint u1)
(define-data-var next-usage-id uint u1)
(define-data-var next-license-id uint u1)
(define-data-var next-dispute-id uint u1)
(define-data-var registration-fee uint u1000000)
(define-data-var platform-paused bool false)

(define-map trademark-registry
  { trademark-id: uint }
  {
    owner: principal,
    name: (string-ascii 100),
    description: (string-ascii 500),
    category: (string-ascii 50),
    registered-at-block: uint,
    expires-at-block: uint,
    status: uint,
    usage-count: uint,
    metadata-uri: (optional (string-ascii 200))
  }
)

(define-map usage-log
  { log-id: uint }
  {
    trademark-id: uint,
    initiator: principal,
    activity-type: (string-ascii 50),
    description: (string-ascii 300),
    logged-at-block: uint,
    location: (optional (string-ascii 100)),
    owner-verified: bool,
    license-id: (optional uint)
  }
)

(define-map license-registry
  { license-id: uint }
  {
    trademark-id: uint,
    licensee: principal,
    licensor: principal,
    license-type: (string-ascii 50),
    starts-at-block: uint,
    ends-at-block: uint,
    fee: uint,
    terms: (string-ascii 500),
    is-active: bool
  }
)

(define-map active-licensee-registry
  { licensee: principal, trademark-id: uint }
  {
    license-id: uint,
    starts-at-block: uint,
    ends-at-block: uint,
    is-valid: bool
  }
)

(define-map ownership-registry
  { owner: principal, trademark-id: uint }
  { confirmed: bool }
)

(define-map usage-stats
  { trademark-id: uint, user: principal }
  { count: uint }
)

(define-map dispute-registry
  { dispute-id: uint }
  {
    trademark-id: uint,
    complainant: principal,
    respondent: principal,
    description: (string-ascii 500),
    status: (string-ascii 20),
    resolution: (optional (string-ascii 500)),
    filed-at-block: uint
  }
)

(define-map revenue-ledger
  { trademark-id: uint }
  { total: uint }
)

(define-private (is-admin (caller principal))
  (is-eq caller platform-admin)
)

(define-private (is-trademark-owner (trademark-id uint) (caller principal))
  (match (map-get? trademark-registry { trademark-id: trademark-id })
    record (is-eq (get owner record) caller)
    false
  )
)

(define-private (is-trademark-active (trademark-id uint))
  (match (map-get? trademark-registry { trademark-id: trademark-id })
    record (and
      (is-eq (get status record) status-active)
      (< stacks-block-height (get expires-at-block record))
    )
    false
  )
)

(define-private (has-valid-license (trademark-id uint) (user principal))
  (match (map-get? active-licensee-registry { licensee: user, trademark-id: trademark-id })
    record (and
      (get is-valid record)
      (>= stacks-block-height (get starts-at-block record))
      (<= stacks-block-height (get ends-at-block record))
    )
    false
  )
)

(define-private (valid-long-text (text (string-ascii 500)))
  (and (> (len text) u0) (<= (len text) u500))
)

(define-private (valid-short-text (text (string-ascii 100)))
  (and (> (len text) u0) (<= (len text) u100))
)

(define-private (valid-category (text (string-ascii 50)))
  (and (> (len text) u0) (<= (len text) u50))
)

(define-private (valid-medium-text (text (string-ascii 300)))
  (and (> (len text) u0) (<= (len text) u300))
)

(define-private (valid-classification (text (string-ascii 50)))
  (and (> (len text) u0) (<= (len text) u50))
)

(define-private (valid-terms (text (string-ascii 500)))
  (and (> (len text) u0) (<= (len text) u500))
)

(define-private (valid-optional-location (loc (optional (string-ascii 100))))
  (match loc
    val (and (> (len val) u0) (<= (len val) u100))
    true
  )
)

(define-private (valid-optional-uri (uri (optional (string-ascii 200))))
  (match uri
    val (and (> (len val) u0) (<= (len val) u200))
    true
  )
)

(define-public (set-platform-paused (paused bool))
  (begin
    (asserts! (is-admin tx-sender) ERR-UNAUTHORIZED)
    (var-set platform-paused paused)
    (ok paused)
  )
)

(define-public (set-registration-fee (new-fee uint))
  (begin
    (asserts! (is-admin tx-sender) ERR-UNAUTHORIZED)
    (asserts! (> new-fee u0) ERR-INVALID-PARAMS)
    (var-set registration-fee new-fee)
    (ok new-fee)
  )
)

(define-public (register-trademark
  (tm-name (string-ascii 100))
  (tm-description (string-ascii 500))
  (tm-category (string-ascii 50))
  (duration-blocks uint)
  (metadata-uri (optional (string-ascii 200)))
)
  (let (
    (new-id (var-get next-trademark-id))
    (fee (var-get registration-fee))
    (expiry-block (+ stacks-block-height duration-blocks))
    (validated-name (begin
      (asserts! (valid-short-text tm-name) ERR-INVALID-PARAMS)
      tm-name))
    (validated-description (begin
      (asserts! (valid-long-text tm-description) ERR-INVALID-PARAMS)
      tm-description))
    (validated-category (begin
      (asserts! (valid-category tm-category) ERR-INVALID-PARAMS)
      tm-category))
    (validated-uri (begin
      (asserts! (valid-optional-uri metadata-uri) ERR-INVALID-PARAMS)
      metadata-uri))
  )
    (asserts! (not (var-get platform-paused)) ERR-UNAUTHORIZED)
    (asserts! (> duration-blocks u0) ERR-INVALID-PARAMS)
    (try! (stx-transfer? fee tx-sender (as-contract tx-sender)))
    (map-set trademark-registry
      { trademark-id: new-id }
      {
        owner: tx-sender,
        name: validated-name,
        description: validated-description,
        category: validated-category,
        registered-at-block: stacks-block-height,
        expires-at-block: expiry-block,
        status: status-active,
        usage-count: u0,
        metadata-uri: validated-uri
      }
    )
    (map-set ownership-registry
      { owner: tx-sender, trademark-id: new-id }
      { confirmed: true }
    )
    (map-set revenue-ledger
      { trademark-id: new-id }
      { total: u0 }
    )
    (var-set next-trademark-id (+ new-id u1))
    (ok new-id)
  )
)

(define-public (log-trademark-usage
  (trademark-id uint)
  (activity-type (string-ascii 50))
  (usage-description (string-ascii 300))
  (location (optional (string-ascii 100)))
)
  (let (
    (checked-trademark-id (begin
      (asserts! (and (> trademark-id u0) (< trademark-id (var-get next-trademark-id))) ERR-INVALID-PARAMS)
      trademark-id))
    (new-log-id (var-get next-usage-id))
    (tm-record (unwrap! (map-get? trademark-registry { trademark-id: checked-trademark-id }) ERR-NOT-FOUND))
    (current-usage-count (get usage-count tm-record))
    (user-count (default-to u0 (get count (map-get? usage-stats { trademark-id: checked-trademark-id, user: tx-sender }))))
    (validated-activity-type (begin
      (asserts! (valid-classification activity-type) ERR-INVALID-PARAMS)
      activity-type))
    (validated-description (begin
      (asserts! (valid-medium-text usage-description) ERR-INVALID-PARAMS)
      usage-description))
    (validated-location (begin
      (asserts! (valid-optional-location location) ERR-INVALID-PARAMS)
      location))
  )
    (asserts! (not (var-get platform-paused)) ERR-UNAUTHORIZED)
    (asserts! (is-trademark-active checked-trademark-id) ERR-EXPIRED)
    (asserts! (or
      (is-trademark-owner checked-trademark-id tx-sender)
      (has-valid-license checked-trademark-id tx-sender)
    ) ERR-LICENSE-REQUIRED)
    (map-set usage-log
      { log-id: new-log-id }
      {
        trademark-id: checked-trademark-id,
        initiator: tx-sender,
        activity-type: validated-activity-type,
        description: validated-description,
        logged-at-block: stacks-block-height,
        location: validated-location,
        owner-verified: false,
        license-id: none
      }
    )
    (map-set trademark-registry
      { trademark-id: checked-trademark-id }
      (merge tm-record { usage-count: (+ current-usage-count u1) })
    )
    (map-set usage-stats
      { trademark-id: checked-trademark-id, user: tx-sender }
      { count: (+ user-count u1) }
    )
    (var-set next-usage-id (+ new-log-id u1))
    (ok new-log-id)
  )
)

(define-public (create-license-agreement
  (trademark-id uint)
  (licensee principal)
  (license-type (string-ascii 50))
  (duration-blocks uint)
  (fee uint)
  (terms (string-ascii 500))
)
  (let (
    (new-license-id (var-get next-license-id))
    (end-block (+ stacks-block-height duration-blocks))
    (validated-licensee (begin
      (asserts! (not (is-eq licensee tx-sender)) ERR-INVALID-PARAMS)
      licensee))
    (validated-type (begin
      (asserts! (valid-classification license-type) ERR-INVALID-PARAMS)
      license-type))
    (validated-fee (begin
      (asserts! (>= fee u0) ERR-INVALID-PARAMS)
      fee))
    (validated-terms (begin
      (asserts! (valid-terms terms) ERR-INVALID-PARAMS)
      terms))
  )
    (asserts! (not (var-get platform-paused)) ERR-UNAUTHORIZED)
    (asserts! (is-trademark-owner trademark-id tx-sender) ERR-UNAUTHORIZED)
    (asserts! (is-trademark-active trademark-id) ERR-EXPIRED)
    (asserts! (> duration-blocks u0) ERR-INVALID-PARAMS)
    (map-set license-registry
      { license-id: new-license-id }
      {
        trademark-id: trademark-id,
        licensee: validated-licensee,
        licensor: tx-sender,
        license-type: validated-type,
        starts-at-block: stacks-block-height,
        ends-at-block: end-block,
        fee: validated-fee,
        terms: validated-terms,
        is-active: true
      }
    )
    (var-set next-license-id (+ new-license-id u1))
    (ok new-license-id)
  )
)

(define-public (activate-license (license-id uint))
  (begin
    (asserts! (and (> license-id u0) (< license-id (var-get next-license-id))) ERR-INVALID-PARAMS)
    (let (
      (license-record (unwrap! (map-get? license-registry { license-id: license-id }) ERR-NOT-FOUND))
      (fee (get fee license-record))
      (licensor (get licensor license-record))
      (trademark-id (get trademark-id license-record))
      (current-revenue (default-to u0 (get total (map-get? revenue-ledger { trademark-id: trademark-id }))))
    )
      (asserts! (not (var-get platform-paused)) ERR-UNAUTHORIZED)
      (asserts! (is-eq (get licensee license-record) tx-sender) ERR-UNAUTHORIZED)
      (asserts! (get is-active license-record) ERR-INVALID-STATE)
      (asserts! (>= stacks-block-height (get starts-at-block license-record)) ERR-INVALID-STATE)
      (asserts! (<= stacks-block-height (get ends-at-block license-record)) ERR-EXPIRED)
      (if (> fee u0)
        (try! (stx-transfer? fee tx-sender licensor))
        true
      )
      (map-set revenue-ledger
        { trademark-id: trademark-id }
        { total: (+ current-revenue fee) }
      )
      (map-set active-licensee-registry
        { licensee: tx-sender, trademark-id: trademark-id }
        {
          license-id: license-id,
          starts-at-block: (get starts-at-block license-record),
          ends-at-block: (get ends-at-block license-record),
          is-valid: true
        }
      )
      (ok true)
    )
  )
)

(define-public (revoke-license (license-id uint))
  (begin
    (asserts! (and (> license-id u0) (< license-id (var-get next-license-id))) ERR-INVALID-PARAMS)
    (let (
      (license-record (unwrap! (map-get? license-registry { license-id: license-id }) ERR-NOT-FOUND))
      (trademark-id (get trademark-id license-record))
      (licensee (get licensee license-record))
    )
      (asserts! (not (var-get platform-paused)) ERR-UNAUTHORIZED)
      (asserts! (is-eq (get licensor license-record) tx-sender) ERR-UNAUTHORIZED)
      (asserts! (get is-active license-record) ERR-INVALID-STATE)
      (map-set license-registry
        { license-id: license-id }
        (merge license-record { is-active: false })
      )
      (map-delete active-licensee-registry { licensee: licensee, trademark-id: trademark-id })
      (ok true)
    )
  )
)

(define-public (expire-license-if-due (license-id uint))
  (begin
    (asserts! (and (> license-id u0) (< license-id (var-get next-license-id))) ERR-INVALID-PARAMS)
    (let (
      (license-record (unwrap! (map-get? license-registry { license-id: license-id }) ERR-NOT-FOUND))
      (trademark-id (get trademark-id license-record))
      (licensee (get licensee license-record))
    )
      (asserts! (get is-active license-record) ERR-INVALID-STATE)
      (if (> stacks-block-height (get ends-at-block license-record))
        (begin
          (map-set license-registry
            { license-id: license-id }
            (merge license-record { is-active: false })
          )
          (map-delete active-licensee-registry { licensee: licensee, trademark-id: trademark-id })
          (ok "expired")
        )
        (ok "active")
      )
    )
  )
)

(define-public (transfer-trademark (trademark-id uint) (new-owner principal))
  (let (
    (tm-record (unwrap! (map-get? trademark-registry { trademark-id: trademark-id }) ERR-NOT-FOUND))
    (validated-owner (begin
      (asserts! (not (is-eq tx-sender new-owner)) ERR-INVALID-PARAMS)
      new-owner))
  )
    (asserts! (not (var-get platform-paused)) ERR-UNAUTHORIZED)
    (asserts! (is-trademark-owner trademark-id tx-sender) ERR-UNAUTHORIZED)
    (map-set trademark-registry
      { trademark-id: trademark-id }
      (merge tm-record {
        owner: validated-owner,
        status: status-transferred
      })
    )
    (map-delete ownership-registry { owner: tx-sender, trademark-id: trademark-id })
    (map-set ownership-registry
      { owner: validated-owner, trademark-id: trademark-id }
      { confirmed: true }
    )
    (ok true)
  )
)

(define-public (renew-trademark (trademark-id uint) (extension-blocks uint))
  (let (
    (tm-record (unwrap! (map-get? trademark-registry { trademark-id: trademark-id }) ERR-NOT-FOUND))
    (fee (var-get registration-fee))
    (current-expiry (get expires-at-block tm-record))
    (new-expiry (+ current-expiry extension-blocks))
  )
    (asserts! (not (var-get platform-paused)) ERR-UNAUTHORIZED)
    (asserts! (is-trademark-owner trademark-id tx-sender) ERR-UNAUTHORIZED)
    (asserts! (> extension-blocks u0) ERR-INVALID-PARAMS)
    (try! (stx-transfer? fee tx-sender (as-contract tx-sender)))
    (map-set trademark-registry
      { trademark-id: trademark-id }
      (merge tm-record {
        expires-at-block: new-expiry,
        status: status-active
      })
    )
    (ok new-expiry)
  )
)

(define-public (file-dispute
  (trademark-id uint)
  (respondent principal)
  (explanation (string-ascii 500))
)
  (let (
    (new-dispute-id (var-get next-dispute-id))
    (validated-trademark-id (begin
      (asserts! (and (> trademark-id u0) (< trademark-id (var-get next-trademark-id))) ERR-INVALID-PARAMS)
      trademark-id))
    (validated-respondent (begin
      (asserts! (not (is-eq tx-sender respondent)) ERR-INVALID-PARAMS)
      respondent))
    (validated-explanation (begin
      (asserts! (valid-long-text explanation) ERR-INVALID-PARAMS)
      explanation))
  )
    (asserts! (not (var-get platform-paused)) ERR-UNAUTHORIZED)
    (asserts! (is-some (map-get? trademark-registry { trademark-id: validated-trademark-id })) ERR-NOT-FOUND)
    (map-set dispute-registry
      { dispute-id: new-dispute-id }
      {
        trademark-id: validated-trademark-id,
        complainant: tx-sender,
        respondent: validated-respondent,
        description: validated-explanation,
        status: "pending",
        resolution: none,
        filed-at-block: stacks-block-height
      }
    )
    (var-set next-dispute-id (+ new-dispute-id u1))
    (ok new-dispute-id)
  )
)

(define-public (verify-usage-record (usage-id uint) (verified bool))
  (let (
    (checked-id (begin
      (asserts! (and (> usage-id u0) (< usage-id (var-get next-usage-id))) ERR-INVALID-PARAMS)
      usage-id))
    (log-record (unwrap! (map-get? usage-log { log-id: checked-id }) ERR-NOT-FOUND))
    (trademark-id (get trademark-id log-record))
  )
    (asserts! (not (var-get platform-paused)) ERR-UNAUTHORIZED)
    (asserts! (is-trademark-owner trademark-id tx-sender) ERR-UNAUTHORIZED)
    (map-set usage-log
      { log-id: checked-id }
      (merge log-record { owner-verified: verified })
    )
    (ok verified)
  )
)

(define-read-only (get-trademark (trademark-id uint))
  (map-get? trademark-registry { trademark-id: trademark-id })
)

(define-read-only (get-usage-log-entry (log-id uint))
  (map-get? usage-log { log-id: log-id })
)

(define-read-only (get-license (license-id uint))
  (map-get? license-registry { license-id: license-id })
)

(define-read-only (check-user-license (trademark-id uint) (user principal))
  (has-valid-license trademark-id user)
)

(define-read-only (get-licensee-record (user principal) (trademark-id uint))
  (map-get? active-licensee-registry { licensee: user, trademark-id: trademark-id })
)

(define-read-only (get-trademark-usage-count (trademark-id uint))
  (match (map-get? trademark-registry { trademark-id: trademark-id })
    record (some (get usage-count record))
    none
  )
)

(define-read-only (get-user-usage-count (trademark-id uint) (user principal))
  (default-to u0 (get count (map-get? usage-stats { trademark-id: trademark-id, user: user })))
)

(define-read-only (get-trademark-revenue (trademark-id uint))
  (default-to u0 (get total (map-get? revenue-ledger { trademark-id: trademark-id })))
)

(define-read-only (get-dispute (dispute-id uint))
  (map-get? dispute-registry { dispute-id: dispute-id })
)

(define-read-only (get-registration-fee)
  (var-get registration-fee)
)

(define-read-only (get-next-trademark-id)
  (var-get next-trademark-id)
)

(define-read-only (check-ownership (trademark-id uint) (owner principal))
  (is-trademark-owner trademark-id owner)
)

(define-read-only (get-platform-paused)
  (var-get platform-paused)
)

(define-read-only (get-platform-stats)
  {
    total-trademarks: (- (var-get next-trademark-id) u1),
    total-usage-logs: (- (var-get next-usage-id) u1),
    total-licenses: (- (var-get next-license-id) u1),
    total-disputes: (- (var-get next-dispute-id) u1),
    registration-fee: (var-get registration-fee),
    is-paused: (var-get platform-paused)
  }
)