;; AquaProof - Water Quality Tokenization and Verification Contract
;; Tokenizes water quality metrics via decentralized oracles,
;; enabling on-chain purity verification and source authentication.

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

;; Error codes
(define-constant ERR-NOT-AUTHORIZED        (err u100))
(define-constant ERR-ALREADY-REGISTERED   (err u101))
(define-constant ERR-SOURCE-NOT-FOUND     (err u102))
(define-constant ERR-ORACLE-NOT-FOUND     (err u103))
(define-constant ERR-ALREADY-ORACLE       (err u104))
(define-constant ERR-INVALID-METRIC       (err u105))
(define-constant ERR-REPORT-NOT-FOUND     (err u106))
(define-constant ERR-INSUFFICIENT-STAKE   (err u107))
(define-constant ERR-ALREADY-VOTED        (err u108))
(define-constant ERR-VOTE-CLOSED          (err u109))
(define-constant ERR-TOKEN-NOT-FOUND      (err u110))
(define-constant ERR-TRANSFER-FAILED      (err u111))
(define-constant ERR-INVALID-PARAMS       (err u112))
(define-constant ERR-COOLDOWN-ACTIVE      (err u113))
(define-constant ERR-DISPUTE-NOT-FOUND    (err u114))
(define-constant ERR-ORACLE-SLASHED       (err u115))

;; Quality thresholds (score out of 1000)
(define-constant PURITY-EXCELLENT  u900)
(define-constant PURITY-GOOD       u700)
(define-constant PURITY-ACCEPTABLE u500)
(define-constant PURITY-POOR       u300)

;; Oracle staking and governance
(define-constant MIN-ORACLE-STAKE       u1000000)  ;; 1 STX in uSTX
(define-constant REPORT-COOLDOWN-BLOCKS u144)      ;; ~1 day
(define-constant DISPUTE-WINDOW-BLOCKS  u720)      ;; ~5 days
(define-constant ORACLE-REWARD-RATE     u50)       ;; 5% of stake per valid report
(define-constant SLASH-RATE             u200)      ;; 20% slash for invalid reports

;; ============================================================
;; FUNGIBLE TOKEN - AQP (AquaProof Token)
;; ============================================================

(define-fungible-token AQP)

;; ============================================================
;; DATA MAPS AND VARIABLES
;; ============================================================

;; Global counters
(define-data-var next-source-id   uint u1)
(define-data-var next-report-id   uint u1)
(define-data-var next-dispute-id  uint u1)
(define-data-var total-reports    uint u0)

;; Water source registration
(define-map water-sources
  { source-id: uint }
  {
    owner:                principal,
    name:                 (string-ascii 64),
    location:             (string-ascii 128),
    source-type:          (string-ascii 32),
    registered-at:        uint,
    active:               bool,
    latest-report-id:     uint,
    report-count:         uint,
    avg-purity-score:     uint,
    certified:            bool,
    certification-expiry: uint
  }
)

;; Source owner index
(define-map sources-by-owner
  { owner: principal, index: uint }
  { source-id: uint }
)
(define-map owner-source-count
  { owner: principal }
  { count: uint }
)

;; Oracle registry
(define-map oracles
  { oracle: principal }
  {
    registered-at:     uint,
    staked-amount:     uint,
    total-reports:     uint,
    valid-reports:     uint,
    slashed:           bool,
    last-report-block: uint,
    reputation-score:  uint   ;; 0-1000
  }
)

;; Water quality reports submitted by oracles
(define-map quality-reports
  { report-id: uint }
  {
    source-id:       uint,
    oracle:          principal,
    submitted-at:    uint,
    block-height:    uint,
    ph-score:        uint,
    turbidity-score: uint,
    tds-score:       uint,
    bacteria-score:  uint,
    chemical-score:  uint,
    ph-value:        uint,   ;; pH * 100, e.g. 700 = 7.00
    turbidity-ntu:   uint,   ;; NTU * 100
    tds-ppm:         uint,   ;; PPM * 100
    purity-score:    uint,   ;; weighted average 0-1000
    ipfs-hash:       (string-ascii 64),
    notes:           (string-ascii 256),
    validated:       bool,
    dispute-id:      uint    ;; 0 = no active dispute
  }
)

;; Dispute records for challenging oracle reports
(define-map disputes
  { dispute-id: uint }
  {
    report-id:      uint,
    challenger:     principal,
    opened-at:      uint,
    closes-at:      uint,
    reason:         (string-ascii 256),
    votes-valid:    uint,
    votes-invalid:  uint,
    resolved:       bool,
    outcome-valid:  bool
  }
)

;; Dispute voting - prevent double votes
(define-map dispute-votes
  { dispute-id: uint, voter: principal }
  { voted-valid: bool, weight: uint }
)

;; Water quality NFT certificates
(define-map quality-certificates
  { token-id: uint }
  {
    source-id:    uint,
    report-id:    uint,
    issued-to:    principal,
    issued-at:    uint,
    expires-at:   uint,
    purity-score: uint,
    grade:        (string-ascii 16)
  }
)
(define-data-var next-token-id uint u1)

;; Certificate ownership
(define-map certificate-owner
  { token-id: uint }
  { owner: principal }
)
(define-map owner-certificates
  { owner: principal, index: uint }
  { token-id: uint }
)
(define-map owner-certificate-count
  { owner: principal }
  { count: uint }
)

;; ============================================================
;; PRIVATE HELPERS
;; ============================================================

(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-registered-oracle (who principal))
  (match (map-get? oracles { oracle: who })
    oracle-data (and (not (get slashed oracle-data)) true)
    false
  )
)

(define-private (get-grade (score uint))
  (if (>= score PURITY-EXCELLENT)
    "EXCELLENT"
    (if (>= score PURITY-GOOD)
      "GOOD"
      (if (>= score PURITY-ACCEPTABLE)
        "ACCEPTABLE"
        "POOR"
      )
    )
  )
)

;; Weighted purity score: ph 20%, turbidity 20%, tds 15%, bacteria 30%, chemical 15%
(define-private (compute-purity-score
    (ph-s uint) (turb-s uint) (tds-s uint) (bact-s uint) (chem-s uint))
  (let (
    (weighted (+
      (* ph-s   u20)
      (* turb-s u20)
      (* tds-s  u15)
      (* bact-s u30)
      (* chem-s u15)
    ))
  )
    (/ weighted u100)
  )
)

(define-private (min-uint (a uint) (b uint))
  (if (<= a b) a b)
)

(define-private (abs-diff (a uint) (b uint))
  (if (>= a b) (- a b) (- b a))
)

;; pH score: optimal 700 (7.00). Score decreases linearly with deviation.
(define-private (compute-ph-score (ph-value uint))
  (let ((deviation (abs-diff ph-value u700)))
    (if (>= deviation u300)
      u0
      (- u1000 (* deviation u3))
    )
  )
)

;; Turbidity: 0 NTU*100 = 1000 score, 50000 NTU*100 (500 NTU) = 0 score
(define-private (compute-turbidity-score (ntu uint))
  (if (>= ntu u50000)
    u0
    (- u1000 (/ (* ntu u1000) u50000))
  )
)

;; TDS: 0 PPM*100 = 1000 score, 50000 PPM*100 (500 PPM) = 0 score
(define-private (compute-tds-score (ppm uint))
  (if (>= ppm u50000)
    u0
    (- u1000 (/ (* ppm u1000) u50000))
  )
)

(define-private (mint-certificate
    (source-id uint)
    (report-id uint)
    (recipient principal)
    (purity-score uint))
  (let (
    (token-id    (var-get next-token-id))
    (grade       (get-grade purity-score))
    (issued-at   stacks-block-height)
    (expires-at  (+ stacks-block-height u52560))  ;; ~1 year
    (owner-count (default-to u0
      (get count (map-get? owner-certificate-count { owner: recipient }))))
  )
    (map-set quality-certificates { token-id: token-id }
      {
        source-id:    source-id,
        report-id:    report-id,
        issued-to:    recipient,
        issued-at:    issued-at,
        expires-at:   expires-at,
        purity-score: purity-score,
        grade:        grade
      }
    )
    (map-set certificate-owner { token-id: token-id } { owner: recipient })
    (map-set owner-certificates { owner: recipient, index: owner-count }
      { token-id: token-id })
    (map-set owner-certificate-count { owner: recipient }
      { count: (+ owner-count u1) })
    (var-set next-token-id (+ token-id u1))
    token-id
  )
)

(define-private (update-source-avg (source-id uint) (new-score uint))
  (match (map-get? water-sources { source-id: source-id })
    source-data
    (let (
      (old-count (get report-count source-data))
      (old-avg   (get avg-purity-score source-data))
      (new-count (+ old-count u1))
      (new-avg   (/ (+ (* old-avg old-count) new-score) new-count))
    )
      (map-set water-sources { source-id: source-id }
        (merge source-data {
          report-count:     new-count,
          avg-purity-score: new-avg,
          latest-report-id: (var-get next-report-id)
        })
      )
      true
    )
    false
  )
)

;; ============================================================
;; ORACLE MANAGEMENT
;; ============================================================

;; Register as an oracle by staking the minimum STX amount
(define-public (register-oracle)
  (let (
    (stake    MIN-ORACLE-STAKE)
    (existing (map-get? oracles { oracle: tx-sender }))
  )
    (asserts! (is-none existing) ERR-ALREADY-ORACLE)
    (try! (stx-transfer? stake tx-sender (as-contract tx-sender)))
    (map-set oracles { oracle: tx-sender }
      {
        registered-at:     stacks-block-height,
        staked-amount:     stake,
        total-reports:     u0,
        valid-reports:     u0,
        slashed:           false,
        last-report-block: u0,
        reputation-score:  u500
      }
    )
    (ok true)
  )
)

;; Oracle adds additional stake to boost voting weight
(define-public (add-oracle-stake (amount uint))
  (let (
    (oracle-data (unwrap! (map-get? oracles { oracle: tx-sender }) ERR-ORACLE-NOT-FOUND))
  )
    (asserts! (not (get slashed oracle-data)) ERR-ORACLE-SLASHED)
    (asserts! (> amount u0) ERR-INVALID-PARAMS)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (map-set oracles { oracle: tx-sender }
      (merge oracle-data { staked-amount: (+ (get staked-amount oracle-data) amount) })
    )
    (ok true)
  )
)

;; Oracle withdraws full stake and exits the registry
(define-public (deregister-oracle)
  (let (
    (oracle-data (unwrap! (map-get? oracles { oracle: tx-sender }) ERR-ORACLE-NOT-FOUND))
    (stake       (get staked-amount oracle-data))
  )
    (asserts! (not (get slashed oracle-data)) ERR-ORACLE-SLASHED)
    (try! (as-contract (stx-transfer? stake tx-sender tx-sender)))
    (map-delete oracles { oracle: tx-sender })
    (ok true)
  )
)

;; ============================================================
;; WATER SOURCE MANAGEMENT
;; ============================================================

;; Register a new water source on-chain
(define-public (register-water-source
    (name        (string-ascii 64))
    (location    (string-ascii 128))
    (source-type (string-ascii 32)))
  (let (
    (source-id   (var-get next-source-id))
    (owner-count (default-to u0
      (get count (map-get? owner-source-count { owner: tx-sender }))))
  )
    (asserts! (> (len name) u0) ERR-INVALID-PARAMS)
    (asserts! (> (len location) u0) ERR-INVALID-PARAMS)
    (map-set water-sources { source-id: source-id }
      {
        owner:                tx-sender,
        name:                 name,
        location:             location,
        source-type:          source-type,
        registered-at:        stacks-block-height,
        active:               true,
        latest-report-id:     u0,
        report-count:         u0,
        avg-purity-score:     u0,
        certified:            false,
        certification-expiry: u0
      }
    )
    (map-set sources-by-owner { owner: tx-sender, index: owner-count }
      { source-id: source-id })
    (map-set owner-source-count { owner: tx-sender }
      { count: (+ owner-count u1) })
    (var-set next-source-id (+ source-id u1))
    (ok source-id)
  )
)

;; Source owner can deactivate their source to stop new reports
(define-public (deactivate-source (source-id uint))
  (let (
    (source-data (unwrap! (map-get? water-sources { source-id: source-id }) ERR-SOURCE-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender (get owner source-data)) ERR-NOT-AUTHORIZED)
    (map-set water-sources { source-id: source-id }
      (merge source-data { active: false })
    )
    (ok true)
  )
)

;; Contract owner grants a timed certification to a water source
(define-public (certify-source (source-id uint) (validity-blocks uint))
  (let (
    (source-data (unwrap! (map-get? water-sources { source-id: source-id }) ERR-SOURCE-NOT-FOUND))
  )
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (> validity-blocks u0) ERR-INVALID-PARAMS)
    (map-set water-sources { source-id: source-id }
      (merge source-data {
        certified:            true,
        certification-expiry: (+ stacks-block-height validity-blocks)
      })
    )
    (ok true)
  )
)

;; ============================================================
;; ORACLE REPORTING
;; ============================================================

;; Oracle submits a water quality report for a registered source
(define-public (submit-quality-report
    (source-id      uint)
    (ph-value       uint)    ;; pH * 100, e.g. 700 = 7.00
    (turbidity-ntu  uint)    ;; NTU * 100
    (tds-ppm        uint)    ;; PPM * 100
    (bacteria-score uint)    ;; direct 0-1000 score
    (chemical-score uint)    ;; direct 0-1000 score
    (ipfs-hash      (string-ascii 64))
    (notes          (string-ascii 256)))
  (let (
    (oracle-data (unwrap! (map-get? oracles { oracle: tx-sender }) ERR-ORACLE-NOT-FOUND))
    (source-data (unwrap! (map-get? water-sources { source-id: source-id }) ERR-SOURCE-NOT-FOUND))
    (report-id   (var-get next-report-id))
    (last-block  (get last-report-block oracle-data))
  )
    (asserts! (not (get slashed oracle-data)) ERR-ORACLE-SLASHED)
    (asserts!
      (or (is-eq last-block u0)
          (>= stacks-block-height (+ last-block REPORT-COOLDOWN-BLOCKS)))
      ERR-COOLDOWN-ACTIVE
    )
    (asserts! (get active source-data) ERR-SOURCE-NOT-FOUND)
    (asserts! (<= bacteria-score u1000) ERR-INVALID-METRIC)
    (asserts! (<= chemical-score u1000) ERR-INVALID-METRIC)

    (let (
      (ph-s   (compute-ph-score ph-value))
      (turb-s (compute-turbidity-score turbidity-ntu))
      (tds-s  (compute-tds-score tds-ppm))
      (bact-s (min-uint bacteria-score u1000))
      (chem-s (min-uint chemical-score u1000))
      (purity (compute-purity-score ph-s turb-s tds-s bact-s chem-s))
    )
      (map-set quality-reports { report-id: report-id }
        {
          source-id:       source-id,
          oracle:          tx-sender,
          submitted-at:    stacks-block-height,
          block-height:    stacks-block-height,
          ph-score:        ph-s,
          turbidity-score: turb-s,
          tds-score:       tds-s,
          bacteria-score:  bact-s,
          chemical-score:  chem-s,
          ph-value:        ph-value,
          turbidity-ntu:   turbidity-ntu,
          tds-ppm:         tds-ppm,
          purity-score:    purity,
          ipfs-hash:       ipfs-hash,
          notes:           notes,
          validated:       false,
          dispute-id:      u0
        }
      )
      (map-set oracles { oracle: tx-sender }
        (merge oracle-data {
          total-reports:     (+ (get total-reports oracle-data) u1),
          last-report-block: stacks-block-height
        })
      )
      (update-source-avg source-id purity)
      (var-set next-report-id (+ report-id u1))
      (var-set total-reports  (+ (var-get total-reports) u1))
      ;; Mint AQP tokens to oracle as a submission reward
      (try! (ft-mint? AQP u100 tx-sender))
      (ok report-id)
    )
  )
)

;; Contract owner or a high-reputation oracle can validate a report
(define-public (validate-report (report-id uint))
  (let (
    (report-data (unwrap! (map-get? quality-reports { report-id: report-id }) ERR-REPORT-NOT-FOUND))
    (oracle-data (unwrap! (map-get? oracles { oracle: (get oracle report-data) }) ERR-ORACLE-NOT-FOUND))
  )
    (asserts!
      (or (is-contract-owner)
          (and (is-registered-oracle tx-sender)
               (>= (get reputation-score
                     (unwrap! (map-get? oracles { oracle: tx-sender }) ERR-ORACLE-NOT-FOUND))
                   u750)))
      ERR-NOT-AUTHORIZED
    )
    (asserts! (not (get validated report-data)) ERR-INVALID-PARAMS)
    (map-set quality-reports { report-id: report-id }
      (merge report-data { validated: true })
    )
    ;; Reward the reporting oracle with a reputation boost
    (map-set oracles { oracle: (get oracle report-data) }
      (merge oracle-data {
        valid-reports:    (+ (get valid-reports oracle-data) u1),
        reputation-score: (min-uint u1000 (+ (get reputation-score oracle-data) u10))
      })
    )
    ;; Issue a quality certificate to the source owner
    (let (
      (source-data (unwrap! (map-get? water-sources { source-id: (get source-id report-data) })
                            ERR-SOURCE-NOT-FOUND))
      (cert-id (mint-certificate
                  (get source-id report-data)
                  report-id
                  (get owner source-data)
                  (get purity-score report-data)))
    )
      (ok cert-id)
    )
  )
)

;; ============================================================
;; DISPUTE MECHANISM
;; ============================================================

;; Anyone can challenge a report within the dispute window
(define-public (open-dispute (report-id uint) (reason (string-ascii 256)))
  (let (
    (report-data (unwrap! (map-get? quality-reports { report-id: report-id }) ERR-REPORT-NOT-FOUND))
    (dispute-id  (var-get next-dispute-id))
  )
    (asserts!
      (<= stacks-block-height
          (+ (get submitted-at report-data) DISPUTE-WINDOW-BLOCKS))
      ERR-VOTE-CLOSED
    )
    (asserts! (is-eq (get dispute-id report-data) u0) ERR-ALREADY-VOTED)
    (map-set disputes { dispute-id: dispute-id }
      {
        report-id:     report-id,
        challenger:    tx-sender,
        opened-at:     stacks-block-height,
        closes-at:     (+ stacks-block-height u144),
        reason:        reason,
        votes-valid:   u0,
        votes-invalid: u0,
        resolved:      false,
        outcome-valid: false
      }
    )
    (map-set quality-reports { report-id: report-id }
      (merge report-data { dispute-id: dispute-id })
    )
    (var-set next-dispute-id (+ dispute-id u1))
    (ok dispute-id)
  )
)

;; Active oracles vote on open disputes; weight is proportional to stake
(define-public (vote-on-dispute (dispute-id uint) (vote-valid bool))
  (let (
    (dispute-data  (unwrap! (map-get? disputes { dispute-id: dispute-id }) ERR-DISPUTE-NOT-FOUND))
    (oracle-data   (unwrap! (map-get? oracles { oracle: tx-sender }) ERR-ORACLE-NOT-FOUND))
    (existing-vote (map-get? dispute-votes { dispute-id: dispute-id, voter: tx-sender }))
  )
    (asserts! (is-registered-oracle tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (not (get resolved dispute-data)) ERR-VOTE-CLOSED)
    (asserts! (< stacks-block-height (get closes-at dispute-data)) ERR-VOTE-CLOSED)
    (asserts! (is-none existing-vote) ERR-ALREADY-VOTED)
    (let (
      (weight (/ (get staked-amount oracle-data) MIN-ORACLE-STAKE))
    )
      (map-set dispute-votes { dispute-id: dispute-id, voter: tx-sender }
        { voted-valid: vote-valid, weight: weight }
      )
      (if vote-valid
        (map-set disputes { dispute-id: dispute-id }
          (merge dispute-data { votes-valid: (+ (get votes-valid dispute-data) weight) })
        )
        (map-set disputes { dispute-id: dispute-id }
          (merge dispute-data { votes-invalid: (+ (get votes-invalid dispute-data) weight) })
        )
      )
      (ok true)
    )
  )
)

;; Anyone can finalize a dispute after the voting window closes
(define-public (resolve-dispute (dispute-id uint))
  (let (
    (dispute-data (unwrap! (map-get? disputes { dispute-id: dispute-id }) ERR-DISPUTE-NOT-FOUND))
    (report-data  (unwrap! (map-get? quality-reports { report-id: (get report-id dispute-data) })
                           ERR-REPORT-NOT-FOUND))
  )
    (asserts! (not (get resolved dispute-data)) ERR-VOTE-CLOSED)
    (asserts! (>= stacks-block-height (get closes-at dispute-data)) ERR-VOTE-CLOSED)
    (let (
      (outcome-valid (>= (get votes-valid dispute-data) (get votes-invalid dispute-data)))
      (oracle-addr   (get oracle report-data))
      (oracle-data   (unwrap! (map-get? oracles { oracle: oracle-addr }) ERR-ORACLE-NOT-FOUND))
    )
      (map-set disputes { dispute-id: dispute-id }
        (merge dispute-data { resolved: true, outcome-valid: outcome-valid })
      )
      (if outcome-valid
        ;; Report upheld: boost oracle reputation
        (map-set oracles { oracle: oracle-addr }
          (merge oracle-data {
            reputation-score: (min-uint u1000 (+ (get reputation-score oracle-data) u20))
          })
        )
        ;; Report invalidated: slash oracle stake and reward challenger
        (let (
          (slash-amount (/ (* (get staked-amount oracle-data) SLASH-RATE) u1000))
          (new-stake    (if (>= (get staked-amount oracle-data) slash-amount)
                          (- (get staked-amount oracle-data) slash-amount)
                          u0))
          (new-rep      (if (>= (get reputation-score oracle-data) u50)
                          (- (get reputation-score oracle-data) u50)
                          u0))
        )
          (map-set oracles { oracle: oracle-addr }
            (merge oracle-data {
              staked-amount:    new-stake,
              reputation-score: new-rep,
              slashed:          (< new-stake MIN-ORACLE-STAKE)
            })
          )
          (try! (as-contract (stx-transfer? slash-amount tx-sender (get challenger dispute-data))))
        )
      )
      (ok outcome-valid)
    )
  )
)

;; ============================================================
;; AQP TOKEN FUNCTIONS
;; ============================================================

(define-public (transfer-aqp (amount uint) (recipient principal))
  (begin
    (asserts! (> amount u0) ERR-INVALID-PARAMS)
    (ft-transfer? AQP amount tx-sender recipient)
  )
)

;; Contract owner can mint AQP for incentive programs or grants
(define-public (mint-aqp (amount uint) (recipient principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (ft-mint? AQP amount recipient)
  )
)

;; ============================================================
;; CERTIFICATE MANAGEMENT
;; ============================================================

;; Transfer a water quality certificate NFT to another principal
(define-public (transfer-certificate (token-id uint) (recipient principal))
  (let (
    (cert-data  (unwrap! (map-get? quality-certificates { token-id: token-id }) ERR-TOKEN-NOT-FOUND))
    (owner-data (unwrap! (map-get? certificate-owner { token-id: token-id }) ERR-TOKEN-NOT-FOUND))
    (recv-count (default-to u0
      (get count (map-get? owner-certificate-count { owner: recipient }))))
  )
    (asserts! (is-eq tx-sender (get owner owner-data)) ERR-NOT-AUTHORIZED)
    (map-set certificate-owner { token-id: token-id } { owner: recipient })
    (map-set owner-certificates { owner: recipient, index: recv-count }
      { token-id: token-id })
    (map-set owner-certificate-count { owner: recipient }
      { count: (+ recv-count u1) })
    (ok true)
  )
)

;; ============================================================
;; READ-ONLY FUNCTIONS
;; ============================================================

(define-read-only (get-water-source (source-id uint))
  (map-get? water-sources { source-id: source-id })
)

(define-read-only (get-quality-report (report-id uint))
  (map-get? quality-reports { report-id: report-id })
)

(define-read-only (get-oracle-info (oracle principal))
  (map-get? oracles { oracle: oracle })
)

(define-read-only (get-dispute (dispute-id uint))
  (map-get? disputes { dispute-id: dispute-id })
)

(define-read-only (get-certificate (token-id uint))
  (map-get? quality-certificates { token-id: token-id })
)

(define-read-only (get-certificate-owner (token-id uint))
  (map-get? certificate-owner { token-id: token-id })
)

(define-read-only (get-aqp-balance (who principal))
  (ft-get-balance AQP who)
)

(define-read-only (get-aqp-total-supply)
  (ft-get-supply AQP)
)

(define-read-only (get-purity-grade (score uint))
  (get-grade score)
)

(define-read-only (get-total-reports)
  (var-get total-reports)
)

(define-read-only (get-next-source-id)
  (var-get next-source-id)
)

(define-read-only (is-source-certified (source-id uint))
  (match (map-get? water-sources { source-id: source-id })
    source-data
    (and (get certified source-data)
         (< stacks-block-height (get certification-expiry source-data)))
    false
  )
)

(define-read-only (is-oracle-active (oracle principal))
  (is-registered-oracle oracle)
)

(define-read-only (get-owner-source-count (owner principal))
  (default-to u0 (get count (map-get? owner-source-count { owner: owner })))
)

(define-read-only (get-owner-source-at (owner principal) (index uint))
  (map-get? sources-by-owner { owner: owner, index: index })
)

(define-read-only (get-owner-certificate-count (owner principal))
  (default-to u0 (get count (map-get? owner-certificate-count { owner: owner })))
)

(define-read-only (get-owner-certificate-at (owner principal) (index uint))
  (map-get? owner-certificates { owner: owner, index: index })
)

;; Full verification check - returns purity info for the latest report on a source
(define-read-only (verify-water-quality (source-id uint))
  (match (map-get? water-sources { source-id: source-id })
    source-data
    (let (
      (latest-id (get latest-report-id source-data))
    )
      (if (is-eq latest-id u0)
        (ok { verified: false, score: u0, grade: "UNVERIFIED", certified: false })
        (match (map-get? quality-reports { report-id: latest-id })
          report-data
          (ok {
            verified:  (get validated report-data),
            score:     (get purity-score report-data),
            grade:     (get-grade (get purity-score report-data)),
            certified: (and (get certified source-data)
                            (< stacks-block-height (get certification-expiry source-data)))
          })
          (ok { verified: false, score: u0, grade: "UNVERIFIED", certified: false })
        )
      )
    )
    ERR-SOURCE-NOT-FOUND
  )
)
