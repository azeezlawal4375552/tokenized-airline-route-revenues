;; Airline Route Tokens
;; Tokenization platform for airline route revenues
;; Enables fractional ownership of specific flight routes
;; with automated revenue distribution and performance tracking

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u401))
(define-constant ERR_NOT_FOUND (err u404))
(define-constant ERR_ALREADY_EXISTS (err u409))
(define-constant ERR_INVALID_AMOUNT (err u400))
(define-constant ERR_INSUFFICIENT_FUNDS (err u402))
(define-constant ERR_ROUTE_INACTIVE (err u410))
(define-constant ERR_INVALID_ROUTE_CODE (err u411))
(define-constant ERR_INVESTMENT_CLOSED (err u412))
(define-constant ERR_MIN_INVESTMENT (err u413))

;; Platform fees (in basis points, 100 = 1%)
(define-constant PLATFORM_FEE u200) ;; 2%
(define-constant MIN_INVESTMENT u100000) ;; 100,000 microSTX minimum

;; Data Variables
(define-data-var next-route-id uint u1)
(define-data-var next-investment-id uint u1)
(define-data-var total-platform-fees uint u0)
(define-data-var total-routes-created uint u0)
(define-data-var total-investments-made uint u0)

;; Route Structure
(define-map routes uint {
  airline: (string-ascii 64),
  route-code: (string-ascii 32), ;; e.g., "JFK-LHR-BA"
  origin: (string-ascii 32),
  destination: (string-ascii 32),
  route-type: (string-ascii 32), ;; "domestic", "international", "cargo"
  total-tokens: uint,
  tokens-sold: uint,
  token-price: uint, ;; in microSTX
  revenue-share-percent: uint, ;; percentage of route revenue shared
  target-amount: uint,
  amount-raised: uint,
  is-active: bool,
  investment-open: bool,
  created-at: uint,
  funding-deadline: uint,
  quarterly-revenue: uint,
  total-distributions: uint,
  load-factor: uint, ;; percentage (0-10000 = 0-100%)
  on-time-performance: uint ;; percentage (0-10000 = 0-100%)
})

;; Investment Structure
(define-map investments uint {
  route-id: uint,
  investor: principal,
  tokens-owned: uint,
  amount-invested: uint,
  total-returns: uint,
  investment-date: uint,
  is-active: bool
})

;; Investor Portfolio Tracking
(define-map investor-portfolios principal {
  total-invested: uint,
  total-returns: uint,
  active-routes: uint,
  total-tokens: uint
})

;; Route Performance Metrics
(define-map route-performance uint {
  revenue-per-seat-mile: uint,
  cost-per-seat-mile: uint,
  average-load-factor: uint,
  cancellation-rate: uint, ;; in basis points
  customer-satisfaction: uint, ;; 0-10000 scale
  fuel-efficiency-score: uint,
  last-updated: uint
})

;; Token Holdings by Route and Investor
(define-map token-holdings { route-id: uint, investor: principal } uint)

;; Distribution History
(define-map distribution-history uint {
  route-id: uint,
  quarter: uint,
  total-distributed: uint,
  revenue-amount: uint,
  distribution-date: uint
})

;; Approved Airlines
(define-map approved-airlines (string-ascii 64) bool)

;; Route Types
(define-map valid-route-types (string-ascii 32) bool)

;; Private Functions

(define-private (is-valid-airline (airline (string-ascii 64)))
  (default-to false (map-get? approved-airlines airline))
)

(define-private (is-valid-route-type (route-type (string-ascii 32)))
  (default-to false (map-get? valid-route-types route-type))
)

(define-private (calculate-platform-fee (amount uint))
  (/ (* amount PLATFORM_FEE) u10000)
)

(define-private (update-investor-portfolio (investor principal) (amount uint) (tokens uint))
  (let ((current-portfolio (default-to { total-invested: u0, total-returns: u0, active-routes: u0, total-tokens: u0 } 
                                      (map-get? investor-portfolios investor))))
    (map-set investor-portfolios investor {
      total-invested: (+ (get total-invested current-portfolio) amount),
      total-returns: (get total-returns current-portfolio),
      active-routes: (+ (get active-routes current-portfolio) u1),
      total-tokens: (+ (get total-tokens current-portfolio) tokens)
    })
  )
)

(define-private (calculate-investor-distribution (route-id uint) (investor principal) (total-revenue uint))
  (let (
    (route-data (unwrap! (map-get? routes route-id) u0))
    (investor-tokens (default-to u0 (map-get? token-holdings { route-id: route-id, investor: investor })))
    (total-tokens (get total-tokens route-data))
    (revenue-share (get revenue-share-percent route-data))
  )
    (if (> total-tokens u0)
      (/ (* (* total-revenue revenue-share) investor-tokens) (* u10000 total-tokens))
      u0
    )
  )
)

;; Public Functions

;; Initialize platform with approved airlines and route types
(define-public (initialize-platform)
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    
    ;; Set approved airlines
    (map-set approved-airlines "Delta Air Lines" true)
    (map-set approved-airlines "American Airlines" true)
    (map-set approved-airlines "United Airlines" true)
    (map-set approved-airlines "Southwest Airlines" true)
    (map-set approved-airlines "British Airways" true)
    (map-set approved-airlines "Emirates" true)
    
    ;; Set valid route types
    (map-set valid-route-types "domestic" true)
    (map-set valid-route-types "international" true)
    (map-set valid-route-types "cargo" true)
    (map-set valid-route-types "seasonal" true)
    
    (ok true)
  )
)

;; Create a new tokenized route
(define-public (create-route
  (airline (string-ascii 64))
  (route-code (string-ascii 32))
  (origin (string-ascii 32))
  (destination (string-ascii 32))
  (route-type (string-ascii 32))
  (total-tokens uint)
  (token-price uint)
  (revenue-share-percent uint)
  (target-amount uint)
  (funding-deadline uint)
)
  (let ((route-id (var-get next-route-id)))
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (is-valid-airline airline) ERR_UNAUTHORIZED)
    (asserts! (is-valid-route-type route-type) ERR_INVALID_ROUTE_CODE)
    (asserts! (> total-tokens u0) ERR_INVALID_AMOUNT)
    (asserts! (> token-price u0) ERR_INVALID_AMOUNT)
    (asserts! (<= revenue-share-percent u10000) ERR_INVALID_AMOUNT) ;; Max 100%
    (asserts! (> target-amount u0) ERR_INVALID_AMOUNT)
    (asserts! (> funding-deadline block-height) ERR_INVALID_AMOUNT)
    
    (map-set routes route-id {
      airline: airline,
      route-code: route-code,
      origin: origin,
      destination: destination,
      route-type: route-type,
      total-tokens: total-tokens,
      tokens-sold: u0,
      token-price: token-price,
      revenue-share-percent: revenue-share-percent,
      target-amount: target-amount,
      amount-raised: u0,
      is-active: true,
      investment-open: true,
      created-at: block-height,
      funding-deadline: funding-deadline,
      quarterly-revenue: u0,
      total-distributions: u0,
      load-factor: u0,
      on-time-performance: u0
    })
    
    ;; Initialize performance metrics
    (map-set route-performance route-id {
      revenue-per-seat-mile: u0,
      cost-per-seat-mile: u0,
      average-load-factor: u0,
      cancellation-rate: u0,
      customer-satisfaction: u5000, ;; 50% default
      fuel-efficiency-score: u0,
      last-updated: block-height
    })
    
    (var-set next-route-id (+ route-id u1))
    (var-set total-routes-created (+ (var-get total-routes-created) u1))
    
    (print {
      event: "route-created",
      route-id: route-id,
      airline: airline,
      route-code: route-code,
      target-amount: target-amount
    })
    
    (ok route-id)
  )
)

;; Invest in a route
(define-public (invest-in-route (route-id uint) (tokens-to-buy uint))
  (let (
    (route-data (unwrap! (map-get? routes route-id) ERR_NOT_FOUND))
    (investment-id (var-get next-investment-id))
    (investment-amount (* tokens-to-buy (get token-price route-data)))
    (platform-fee (calculate-platform-fee investment-amount))
    (net-investment (- investment-amount platform-fee))
    (current-holdings (default-to u0 (map-get? token-holdings { route-id: route-id, investor: tx-sender })))
  )
    (asserts! (get is-active route-data) ERR_ROUTE_INACTIVE)
    (asserts! (get investment-open route-data) ERR_INVESTMENT_CLOSED)
    (asserts! (<= block-height (get funding-deadline route-data)) ERR_INVESTMENT_CLOSED)
    (asserts! (>= investment-amount MIN_INVESTMENT) ERR_MIN_INVESTMENT)
    (asserts! (>= (- (get total-tokens route-data) (get tokens-sold route-data)) tokens-to-buy) ERR_INSUFFICIENT_FUNDS)
    
    ;; Transfer investment amount
    (try! (stx-transfer? investment-amount tx-sender (as-contract tx-sender)))
    
    ;; Update platform fees
    (var-set total-platform-fees (+ (var-get total-platform-fees) platform-fee))
    
    ;; Create investment record
    (map-set investments investment-id {
      route-id: route-id,
      investor: tx-sender,
      tokens-owned: tokens-to-buy,
      amount-invested: investment-amount,
      total-returns: u0,
      investment-date: block-height,
      is-active: true
    })
    
    ;; Update token holdings
    (map-set token-holdings { route-id: route-id, investor: tx-sender } (+ current-holdings tokens-to-buy))
    
    ;; Update route data
    (map-set routes route-id (merge route-data {
      tokens-sold: (+ (get tokens-sold route-data) tokens-to-buy),
      amount-raised: (+ (get amount-raised route-data) net-investment)
    }))
    
    ;; Update investor portfolio
    (update-investor-portfolio tx-sender investment-amount tokens-to-buy)
    
    (var-set next-investment-id (+ investment-id u1))
    (var-set total-investments-made (+ (var-get total-investments-made) u1))
    
    (print {
      event: "investment-made",
      route-id: route-id,
      investor: tx-sender,
      tokens-bought: tokens-to-buy,
      amount: investment-amount
    })
    
    (ok investment-id)
  )
)

;; Distribute quarterly revenue to token holders
(define-public (distribute-revenue (route-id uint) (revenue-amount uint) (quarter uint))
  (let (
    (route-data (unwrap! (map-get? routes route-id) ERR_NOT_FOUND))
    (revenue-share (get revenue-share-percent route-data))
    (distribution-amount (/ (* revenue-amount revenue-share) u10000))
    (platform-fee (calculate-platform-fee distribution-amount))
    (net-distribution (- distribution-amount platform-fee))
  )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (get is-active route-data) ERR_ROUTE_INACTIVE)
    (asserts! (> revenue-amount u0) ERR_INVALID_AMOUNT)
    
    ;; Update platform fees
    (var-set total-platform-fees (+ (var-get total-platform-fees) platform-fee))
    
    ;; Update route revenue data
    (map-set routes route-id (merge route-data {
      quarterly-revenue: revenue-amount,
      total-distributions: (+ (get total-distributions route-data) net-distribution)
    }))
    
    ;; Record distribution
    (map-set distribution-history (var-get next-investment-id) {
      route-id: route-id,
      quarter: quarter,
      total-distributed: net-distribution,
      revenue-amount: revenue-amount,
      distribution-date: block-height
    })
    
    (print {
      event: "revenue-distributed",
      route-id: route-id,
      revenue-amount: revenue-amount,
      distribution-amount: net-distribution,
      quarter: quarter
    })
    
    (ok true)
  )
)

;; Update route performance metrics
(define-public (update-route-performance
  (route-id uint)
  (load-factor uint)
  (on-time-performance uint)
  (revenue-per-seat-mile uint)
  (cost-per-seat-mile uint)
  (cancellation-rate uint)
  (customer-satisfaction uint)
)
  (let ((route-data (unwrap! (map-get? routes route-id) ERR_NOT_FOUND)))
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (get is-active route-data) ERR_ROUTE_INACTIVE)
    (asserts! (<= load-factor u10000) ERR_INVALID_AMOUNT)
    (asserts! (<= on-time-performance u10000) ERR_INVALID_AMOUNT)
    (asserts! (<= customer-satisfaction u10000) ERR_INVALID_AMOUNT)
    
    ;; Update route basic metrics
    (map-set routes route-id (merge route-data {
      load-factor: load-factor,
      on-time-performance: on-time-performance
    }))
    
    ;; Update detailed performance metrics
    (map-set route-performance route-id {
      revenue-per-seat-mile: revenue-per-seat-mile,
      cost-per-seat-mile: cost-per-seat-mile,
      average-load-factor: load-factor,
      cancellation-rate: cancellation-rate,
      customer-satisfaction: customer-satisfaction,
      fuel-efficiency-score: (if (> cost-per-seat-mile u0) (/ (* revenue-per-seat-mile u10000) cost-per-seat-mile) u0),
      last-updated: block-height
    })
    
    (print {
      event: "performance-updated",
      route-id: route-id,
      load-factor: load-factor,
      on-time-performance: on-time-performance
    })
    
    (ok true)
  )
)

;; Close investment for a route
(define-public (close-route-investment (route-id uint))
  (let ((route-data (unwrap! (map-get? routes route-id) ERR_NOT_FOUND)))
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (get is-active route-data) ERR_ROUTE_INACTIVE)
    
    (map-set routes route-id (merge route-data { investment-open: false }))
    
    (print {
      event: "investment-closed",
      route-id: route-id,
      final-amount-raised: (get amount-raised route-data),
      tokens-sold: (get tokens-sold route-data)
    })
    
    (ok true)
  )
)

;; Read-only functions

(define-read-only (get-route (route-id uint))
  (map-get? routes route-id)
)

(define-read-only (get-investment (investment-id uint))
  (map-get? investments investment-id)
)

(define-read-only (get-investor-portfolio (investor principal))
  (map-get? investor-portfolios investor)
)

(define-read-only (get-token-holdings (route-id uint) (investor principal))
  (default-to u0 (map-get? token-holdings { route-id: route-id, investor: investor }))
)

(define-read-only (get-route-performance (route-id uint))
  (map-get? route-performance route-id)
)

(define-read-only (calculate-investor-returns (route-id uint) (investor principal) (revenue-amount uint))
  (calculate-investor-distribution route-id investor revenue-amount)
)

(define-read-only (get-platform-stats)
  {
    total-routes: (- (var-get next-route-id) u1),
    total-investments: (- (var-get next-investment-id) u1),
    total-platform-fees: (var-get total-platform-fees),
    routes-created: (var-get total-routes-created),
    investments-made: (var-get total-investments-made)
  }
)

(define-read-only (is-airline-approved (airline (string-ascii 64)))
  (is-valid-airline airline)
)

(define-read-only (is-route-type-valid (route-type (string-ascii 32)))
  (is-valid-route-type route-type)
)

