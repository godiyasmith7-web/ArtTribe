;; ArtTribe - Indigenous Art Registry Contract
;; Protects and preserves indigenous cultural heritage through blockchain technology

;; Constants
(define-constant ERR-NOT-AUTHORIZED (err u101))
(define-constant ERR-NOT-FOUND (err u102))
(define-constant ERR-ALREADY-EXISTS (err u103))
(define-constant ERR-INVALID-PARAMETERS (err u104))
(define-constant ERR-TRANSFER-RESTRICTED (err u105))
(define-constant ERR-SACRED-ART-PROTECTED (err u106))
(define-constant ERR-INSUFFICIENT-FUNDS (err u107))

;; Contract owner
(define-constant CONTRACT-OWNER tx-sender)

;; Data Variables
(define-data-var next-artwork-id uint u1)
(define-data-var total-artworks uint u0)
(define-data-var platform-fee uint u100) ;; 1% in basis points

;; Data Maps

;; Core artwork registry
(define-map artworks uint {
  id: uint,
  title: (string-ascii 100),
  artist: principal,
  cultural-community: (string-ascii 50),
  creation-date: uint,
  materials: (string-ascii 200),
  cultural-significance: (string-ascii 500),
  is-sacred: bool,
  verification-status: (string-ascii 20),
  registered-at: uint,
  current-owner: principal,
  transfer-count: uint,
  royalty-percentage: uint
})

;; Ownership tracking
(define-map artwork-owners { artwork-id: uint } principal)
(define-map artist-artworks { artist: principal } (list 100 uint))
(define-map owner-artworks { owner: principal } (list 100 uint))

;; Transfer history
(define-map transfer-history { artwork-id: uint, transfer-id: uint } {
  from-owner: principal,
  to-owner: principal,
  transfer-date: uint,
  transfer-price: uint
})

;; Sacred art protections
(define-map sacred-art-permissions { artwork-id: uint, user: principal } bool)
(define-map community-elders { community: (string-ascii 50), elder: principal } bool)

;; Artist verification
(define-map verified-artists principal {
  is-verified: bool,
  cultural-community: (string-ascii 50),
  verification-date: uint,
  verifier: principal
})

;; Revenue tracking
(define-map artwork-earnings { artwork-id: uint } uint)
(define-map artist-earnings { artist: principal } uint)

;; Public Functions

;; Register new artwork
(define-public (register-artwork 
  (title (string-ascii 100))
  (cultural-community (string-ascii 50))
  (materials (string-ascii 200))
  (cultural-significance (string-ascii 500))
  (is-sacred bool)
  (royalty-percentage uint))
  (let (
    (artwork-id (var-get next-artwork-id))
    (current-time stacks-block-height)
  )
    ;; Validate parameters
    (asserts! (> (len title) u0) ERR-INVALID-PARAMETERS)
    (asserts! (> (len cultural-community) u0) ERR-INVALID-PARAMETERS)
    (asserts! (<= royalty-percentage u1000) ERR-INVALID-PARAMETERS) ;; Max 10%
    
    ;; Create artwork record
    (map-set artworks artwork-id {
      id: artwork-id,
      title: title,
      artist: tx-sender,
      cultural-community: cultural-community,
      creation-date: current-time,
      materials: materials,
      cultural-significance: cultural-significance,
      is-sacred: is-sacred,
      verification-status: "pending",
      registered-at: current-time,
      current-owner: tx-sender,
      transfer-count: u0,
      royalty-percentage: royalty-percentage
    })
    
    ;; Update ownership tracking
    (map-set artwork-owners { artwork-id: artwork-id } tx-sender)
    
    ;; Update artist artworks list
    (let ((current-list (default-to (list) (map-get? artist-artworks { artist: tx-sender }))))
      (map-set artist-artworks { artist: tx-sender } (unwrap-panic (as-max-len? (append current-list artwork-id) u100)))
    )
    
    ;; Update owner artworks list
    (let ((owner-list (default-to (list) (map-get? owner-artworks { owner: tx-sender }))))
      (map-set owner-artworks { owner: tx-sender } (unwrap-panic (as-max-len? (append owner-list artwork-id) u100)))
    )
    
    ;; Update counters
    (var-set next-artwork-id (+ artwork-id u1))
    (var-set total-artworks (+ (var-get total-artworks) u1))
    
    (print {
      event: "artwork-registered",
      artwork-id: artwork-id,
      artist: tx-sender,
      title: title,
      cultural-community: cultural-community,
      is-sacred: is-sacred
    })
    
    (ok artwork-id)
  )
)

;; Transfer artwork ownership
(define-public (transfer-artwork (artwork-id uint) (new-owner principal) (price uint))
  (let (
    (artwork (unwrap! (map-get? artworks artwork-id) ERR-NOT-FOUND))
    (current-owner (get current-owner artwork))
    (is-sacred (get is-sacred artwork))
    (current-time stacks-block-height)
    (transfer-id (get transfer-count artwork))
  )
    ;; Authorization checks
    (asserts! (is-eq tx-sender current-owner) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-eq current-owner new-owner)) ERR-INVALID-PARAMETERS)
    
    ;; Sacred art protection check
    (if is-sacred
      (asserts! (default-to false (map-get? sacred-art-permissions { artwork-id: artwork-id, user: new-owner })) ERR-SACRED-ART-PROTECTED)
      true
    )
    
    ;; Process payment if price > 0
    (if (> price u0)
      (begin
        (let (
          (artist (get artist artwork))
          (royalty-amount (/ (* price (get royalty-percentage artwork)) u10000))
          (platform-fee-amount (/ (* price (var-get platform-fee)) u10000))
          (seller-amount (- price (+ royalty-amount platform-fee-amount)))
        )
          ;; Transfer payment
          (try! (stx-transfer? seller-amount tx-sender current-owner))
          
          ;; Pay royalty to artist
          (if (and (> royalty-amount u0) (not (is-eq artist current-owner)))
            (try! (stx-transfer? royalty-amount tx-sender artist))
            true
          )
          
          ;; Pay platform fee
          (if (> platform-fee-amount u0)
            (try! (stx-transfer? platform-fee-amount tx-sender CONTRACT-OWNER))
            true
          )
          
          ;; Update earnings
          (map-set artwork-earnings { artwork-id: artwork-id } 
            (+ (default-to u0 (map-get? artwork-earnings { artwork-id: artwork-id })) price))
          (map-set artist-earnings { artist: artist }
            (+ (default-to u0 (map-get? artist-earnings { artist: artist })) royalty-amount))
        )
      )
      true
    )
    
    ;; Record transfer history
    (map-set transfer-history { artwork-id: artwork-id, transfer-id: transfer-id } {
      from-owner: current-owner,
      to-owner: new-owner,
      transfer-date: current-time,
      transfer-price: price
    })
    
    ;; Update artwork record
    (map-set artworks artwork-id (merge artwork {
      current-owner: new-owner,
      transfer-count: (+ transfer-id u1)
    }))
    
    ;; Update ownership maps
    (map-set artwork-owners { artwork-id: artwork-id } new-owner)
    
    ;; Update new owner artwork list (simplified - no removal from old owner)
    (let ((new-owner-list (default-to (list) (map-get? owner-artworks { owner: new-owner }))))
      (map-set owner-artworks { owner: new-owner } 
        (unwrap-panic (as-max-len? (append new-owner-list artwork-id) u100)))
    )
    
    (print {
      event: "artwork-transferred",
      artwork-id: artwork-id,
      from: current-owner,
      to: new-owner,
      price: price,
      transfer-id: transfer-id
    })
    
    (ok transfer-id)
  )
)

;; Grant sacred art permission
(define-public (grant-sacred-permission (artwork-id uint) (user principal))
  (let (
    (artwork (unwrap! (map-get? artworks artwork-id) ERR-NOT-FOUND))
    (artist (get artist artwork))
    (community (get cultural-community artwork))
  )
    ;; Only artist or community elder can grant permission
    (asserts! (or 
      (is-eq tx-sender artist)
      (default-to false (map-get? community-elders { community: community, elder: tx-sender }))
    ) ERR-NOT-AUTHORIZED)
    
    (asserts! (get is-sacred artwork) ERR-INVALID-PARAMETERS)
    
    (map-set sacred-art-permissions { artwork-id: artwork-id, user: user } true)
    
    (print {
      event: "sacred-permission-granted",
      artwork-id: artwork-id,
      user: user,
      granted-by: tx-sender
    })
    
    (ok true)
  )
)

;; Register community elder
(define-public (register-elder (community (string-ascii 50)) (elder principal))
  (begin
    ;; Only contract owner can register elders for now
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    
    (map-set community-elders { community: community, elder: elder } true)
    
    (print {
      event: "elder-registered",
      community: community,
      elder: elder
    })
    
    (ok true)
  )
)

;; Verify artist
(define-public (verify-artist (artist principal) (cultural-community (string-ascii 50)))
  (let (
    (current-time stacks-block-height)
  )
    ;; Only contract owner can verify artists for now
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    
    (map-set verified-artists artist {
      is-verified: true,
      cultural-community: cultural-community,
      verification-date: current-time,
      verifier: tx-sender
    })
    
    (print {
      event: "artist-verified",
      artist: artist,
      community: cultural-community,
      verifier: tx-sender
    })
    
    (ok true)
  )
)

;; Read-only functions

;; Get artwork details
(define-read-only (get-artwork (artwork-id uint))
  (map-get? artworks artwork-id)
)

;; Get artwork owner
(define-read-only (get-artwork-owner (artwork-id uint))
  (map-get? artwork-owners { artwork-id: artwork-id })
)

;; Get artist artworks
(define-read-only (get-artist-artworks (artist principal))
  (map-get? artist-artworks { artist: artist })
)

;; Get owner artworks
(define-read-only (get-owner-artworks (owner principal))
  (map-get? owner-artworks { owner: owner })
)

;; Get transfer history
(define-read-only (get-transfer-history (artwork-id uint) (transfer-id uint))
  (map-get? transfer-history { artwork-id: artwork-id, transfer-id: transfer-id })
)

;; Check sacred permission
(define-read-only (has-sacred-permission (artwork-id uint) (user principal))
  (default-to false (map-get? sacred-art-permissions { artwork-id: artwork-id, user: user }))
)

;; Check if elder
(define-read-only (is-community-elder (community (string-ascii 50)) (elder principal))
  (default-to false (map-get? community-elders { community: community, elder: elder }))
)

;; Get artist verification
(define-read-only (get-artist-verification (artist principal))
  (map-get? verified-artists artist)
)

;; Get artwork earnings
(define-read-only (get-artwork-earnings (artwork-id uint))
  (default-to u0 (map-get? artwork-earnings { artwork-id: artwork-id }))
)

;; Get artist earnings
(define-read-only (get-artist-earnings (artist principal))
  (default-to u0 (map-get? artist-earnings { artist: artist }))
)

;; Get total artworks count
(define-read-only (get-total-artworks)
  (var-get total-artworks)
)

;; Get next artwork ID
(define-read-only (get-next-artwork-id)
  (var-get next-artwork-id)
)

;; title: art-registry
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

