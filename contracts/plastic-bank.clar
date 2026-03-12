;; PlasticFi: Blockchain Plastic Bank - Exchange waste for digital credits
;; One-contract MVP, no traits and no cross-contract calls

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Constants
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; error codes
(define-constant ERR_U100_NOT_BOOTSTRAPPED u100)
(define-constant ERR_U101_ALREADY_BOOTSTRAPPED u101)
(define-constant ERR_U200_PAUSED u200)
(define-constant ERR_U201_NOT_PAUSED u201)
(define-constant ERR_U300_NOT_REGISTERED u300)
(define-constant ERR_U301_ALREADY_REGISTERED u301)
(define-constant ERR_U400_INVALID_PARAM u400)
(define-constant ERR_U401_NOT_OWNER u401)
(define-constant ERR_U402_INSUFFICIENT_BALANCE u402)
(define-constant ERR_U403_ZERO_AMOUNT u403)
(define-constant ERR_U404_BELOW_MIN_DEPOSIT u404)
(define-constant ERR_U405_UNKNOWN_REDEMPTION u405)
(define-constant ERR_U406_BAD_STATUS u406)
(define-constant ERR_U407_UNKNOWN_DEPOSIT u407)

;; status codes for redemptions
(define-constant STATUS_PENDING u0)
(define-constant STATUS_APPROVED u1)
(define-constant STATUS_REJECTED u2)
(define-constant STATUS_CANCELED u3)

;; waste type codes
(define-constant WASTE_PET u1)
(define-constant WASTE_HDPE u2)
(define-constant WASTE_PVC u3)
(define-constant WASTE_LDPE u4)
(define-constant WASTE_PP u5)
(define-constant WASTE_PS u6)
(define-constant WASTE_OTHER u7)

;; math constants
(define-constant ONE_KILO_GRAMS u1000)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Data variables
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; Owner is bootstrapped once via `bootstrap-owner`
(define-data-var contract-owner (optional principal) none)

;; Pausable circuit breaker for state-changing ops
(define-data-var paused bool false)

;; Credits minted per kilogram of plastic waste (must be > 0)
(define-data-var rate-per-kg uint u100)

;; Minimum grams allowed per deposit
(define-data-var min-deposit-grams uint u100)

;; Total supply of credits minted minus burned
(define-data-var total-supply uint u0)

;; Total credits currently reserved in escrow for pending redemptions
(define-data-var total-escrowed uint u0)

;; ID counters
(define-data-var next-deposit-id uint u1)
(define-data-var next-redemption-id uint u1)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Data maps
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; Simple balance ledger
(define-map balances
  { account: principal }
  { balance: uint })

;; Registered collectors
(define-map collectors
  { account: principal }
  {
    name: (string-ascii 64),
    region: (string-ascii 64),
    joined-at: uint
  })

;; Deposit records
(define-map deposits
  { id: uint }
  {
    who: principal,
    waste-type: uint,
    grams: uint,
    credits: uint,
    note: (string-ascii 64)
  })

;; Redemption requests
(define-map redemptions
  { id: uint }
  {
    who: principal,
    amount: uint,
    status: uint,
    note: (string-ascii 64)
  })

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Private helpers (Response-based for easy propagation with try!)
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-private (expect-owner)
  (match (var-get contract-owner)
    owner-principal
      (if (is-eq owner-principal tx-sender)
          (ok true)
          (err ERR_U401_NOT_OWNER))
    (err ERR_U100_NOT_BOOTSTRAPPED)))

(define-private (expect-not-paused)
  (if (var-get paused)
      (err ERR_U200_PAUSED)
      (ok true)))

(define-private (balance-of (who principal))
  (let (
        (entry (default-to { balance: u0 }
                           (map-get? balances { account: who })))
       )
    (get balance entry)))

(define-private (set-balance (who principal) (amount uint))
  (map-set balances { account: who } { balance: amount }))

(define-private (mint (to principal) (amount uint))
  (let (
        (current (balance-of to))
        (new (+ current amount))
       )
    (begin
      (set-balance to new)
      (var-set total-supply (+ (var-get total-supply) amount))
      true)))

(define-private (burn (from principal) (amount uint))
  (let (
        (current (balance-of from))
       )
    (if (< current amount)
        (err ERR_U402_INSUFFICIENT_BALANCE)
(begin
          (set-balance from (- current amount))
          (var-set total-supply (- (var-get total-supply) amount))
          (ok (- current amount))))))

(define-private (transfer-internal (from principal) (to principal) (amount uint))
  (let (
        (from-bal (balance-of from))
        (to-bal (balance-of to))
       )
    (if (or (is-eq amount u0) (> amount from-bal))
        (err (if (is-eq amount u0) ERR_U403_ZERO_AMOUNT ERR_U402_INSUFFICIENT_BALANCE))
(begin
          (set-balance from (- from-bal amount))
          (set-balance to (+ to-bal amount))
          (ok true)))))

(define-private (take-deposit-id)
  (let ((id (var-get next-deposit-id)))
    (begin (var-set next-deposit-id (+ id u1)) id)))

(define-private (take-redemption-id)
  (let ((id (var-get next-redemption-id)))
    (begin (var-set next-redemption-id (+ id u1)) id)))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Public admin functions
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-public (bootstrap-owner)
  (match (var-get contract-owner)
    some-owner (err ERR_U101_ALREADY_BOOTSTRAPPED)
    (begin
      (var-set contract-owner (some tx-sender))
      (ok true))))

(define-public (pause)
  (begin
    (try! (expect-owner))
    (if (var-get paused)
        (err ERR_U201_NOT_PAUSED)
        (begin (var-set paused true) (ok true)))))

(define-public (unpause)
  (begin
    (try! (expect-owner))
    (if (not (var-get paused))
        (err ERR_U201_NOT_PAUSED)
        (begin (var-set paused false) (ok true)))))

(define-public (set-rate-per-kg (new-rate uint))
  (begin
    (try! (expect-owner))
    (if (is-eq new-rate u0)
        (err ERR_U400_INVALID_PARAM)
        (begin (var-set rate-per-kg new-rate) (ok new-rate)))))

(define-public (set-min-deposit-grams (min-g uint))
  (begin
    (try! (expect-owner))
    (if (is-eq min-g u0)
        (err ERR_U400_INVALID_PARAM)
        (begin (var-set min-deposit-grams min-g) (ok min-g)))))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Collector lifecycle
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-public (register-collector (name (string-ascii 64)) (region (string-ascii 64)))
  (let ((existing (map-get? collectors { account: tx-sender })))
    (if (is-some existing)
        (err ERR_U301_ALREADY_REGISTERED)
        (begin
          (map-set collectors { account: tx-sender }
                   { name: name, region: region, joined-at: (var-get next-deposit-id) })
          (ok true)))))

(define-read-only (get-collector (who principal))
  (map-get? collectors { account: who }))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Deposits and minting
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-read-only (compute-credits (grams uint))
  (/ (* grams (var-get rate-per-kg)) ONE_KILO_GRAMS))

(define-public (deposit-waste (waste-type uint) (grams uint) (note (string-ascii 64)))
  (begin
    (try! (expect-not-paused))
    (if (or (is-eq grams u0) (< grams (var-get min-deposit-grams)))
        (err (if (is-eq grams u0) ERR_U403_ZERO_AMOUNT ERR_U404_BELOW_MIN_DEPOSIT))
(let (
              (credits (compute-credits grams))
              (id (take-deposit-id))
             )
          (if (is-eq credits u0)
              (err ERR_U400_INVALID_PARAM)
(begin
                (mint tx-sender credits)
                (map-set deposits { id: id }
                         { who: tx-sender,
                           waste-type: waste-type,
                           grams: grams,
                           credits: credits,
                           note: note })
                (ok id)))))))

(define-read-only (get-deposit (id uint))
  (map-get? deposits { id: id }))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Transfers
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-public (transfer (to principal) (amount uint))
  (begin
    (try! (expect-not-paused))
    (if (is-eq tx-sender to)
        (err ERR_U400_INVALID_PARAM)
        (transfer-internal tx-sender to amount))))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Redemptions (escrow + burn on approval)
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-public (redeem-request (amount uint) (note (string-ascii 64)))
  (begin
    (try! (expect-not-paused))
    (if (is-eq amount u0)
        (err ERR_U403_ZERO_AMOUNT)
        (let ((bal (balance-of tx-sender)))
          (if (> amount bal)
              (err ERR_U402_INSUFFICIENT_BALANCE)
(let ((id (take-redemption-id)))
(begin
                ;; move to escrow (deduct from balance, increase total-escrowed)
                (set-balance tx-sender (- bal amount))
                (var-set total-escrowed (+ (var-get total-escrowed) amount))
                (map-set redemptions { id: id }
                         { who: tx-sender, amount: amount, status: STATUS_PENDING, note: note })
                (ok id))))))))

(define-read-only (get-redemption (id uint))
  (map-get? redemptions { id: id }))

(define-public (approve-redemption (id uint))
  (begin
    (try! (expect-owner))
    (match (map-get? redemptions { id: id })
      redeem
        (if (is-eq (get status redeem) STATUS_PENDING)
            (let ((amt (get amount redeem)) (who (get who redeem)))
              (begin
                ;; burn from escrow: decrease total-escrowed, decrease total-supply
                (var-set total-escrowed (- (var-get total-escrowed) amt))
                (var-set total-supply (- (var-get total-supply) amt))
                (map-set redemptions { id: id }
                         { who: who, amount: amt, status: STATUS_APPROVED, note: (get note redeem) })
                (ok true)))
            (err ERR_U406_BAD_STATUS))
      (err ERR_U405_UNKNOWN_REDEMPTION))))

(define-public (reject-redemption (id uint))
  (begin
    (try! (expect-owner))
    (match (map-get? redemptions { id: id })
      redeem
        (if (is-eq (get status redeem) STATUS_PENDING)
            (let ((amt (get amount redeem)) (who (get who redeem)) (note (get note redeem)))
              (let ((who-bal (balance-of who)))
(begin
                ;; refund from escrow: decrease total-escrowed, return to balance
                (var-set total-escrowed (- (var-get total-escrowed) amt))
                (set-balance who (+ who-bal amt))
                (map-set redemptions { id: id }
                         { who: who, amount: amt, status: STATUS_REJECTED, note: note })
                (ok true))))
            (err ERR_U406_BAD_STATUS))
      (err ERR_U405_UNKNOWN_REDEMPTION))))

(define-public (cancel-redemption (id uint))
  (begin
    (try! (expect-not-paused))
    (match (map-get? redemptions { id: id })
      redeem
        (if (and (is-eq (get status redeem) STATUS_PENDING)
                 (is-eq (get who redeem) tx-sender))
            (let ((amt (get amount redeem)) (note (get note redeem)))
              (let ((bal (balance-of tx-sender)))
(begin
                  (var-set total-escrowed (- (var-get total-escrowed) amt))
                  (set-balance tx-sender (+ bal amt))
                  (map-set redemptions { id: id }
                           { who: tx-sender, amount: amt, status: STATUS_CANCELED, note: note })
                  (ok true))))
            (err ERR_U406_BAD_STATUS))
      (err ERR_U405_UNKNOWN_REDEMPTION))))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Read-only views
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-read-only (get-balance (who principal)) (balance-of who))

(define-read-only (get-my-balance) (balance-of tx-sender))

(define-read-only (get-total-supply) (var-get total-supply))

(define-read-only (get-total-escrowed) (var-get total-escrowed))

(define-read-only (get-rate-per-kg) (var-get rate-per-kg))

(define-read-only (get-min-deposit-grams) (var-get min-deposit-grams))

(define-read-only (is-paused) (var-get paused))

(define-read-only (owner) (var-get contract-owner))

(define-read-only (status-label (status uint))
  (if (is-eq status STATUS_PENDING) "pending"
      (if (is-eq status STATUS_APPROVED) "approved"
          (if (is-eq status STATUS_REJECTED) "rejected"
              (if (is-eq status STATUS_CANCELED) "canceled" "unknown")))))
