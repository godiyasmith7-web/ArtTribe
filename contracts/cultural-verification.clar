;; ArtTribe - Cultural Verification Contract
;; Handles cultural authenticity verification and community endorsements

;; Constants
(define-constant ERR-NOT-AUTHORIZED (err u201))
(define-constant ERR-NOT-FOUND (err u202))
(define-constant ERR-ALREADY-EXISTS (err u203))
(define-constant ERR-INVALID-PARAMETERS (err u204))
(define-constant ERR-VERIFICATION-CLOSED (err u205))
(define-constant ERR-INSUFFICIENT-ENDORSEMENTS (err u206))
(define-constant ERR-DUPLICATE-ENDORSEMENT (err u207))

;; Contract owner
(define-constant CONTRACT-OWNER tx-sender)

;; Data Variables
(define-data-var next-verification-id uint u1)
(define-data-var total-verifications uint u0)
(define-data-var min-endorsements uint u3) ;; Minimum endorsements required
(define-data-var verification-period uint u1008) ;; ~1 week in blocks

;; Data Maps

;; Verification requests
(define-map verification-requests uint {
  id: uint,
  artwork-id: uint,
  requester: principal,
  cultural-community: (string-ascii 50),
  verification-type: (string-ascii 30),
  description: (string-ascii 500),
  evidence-hash: (string-ascii 64),
  requested-at: uint,
  status: (string-ascii 20),
  deadline: uint,
  final-decision: bool,
  decision-reason: (string-ascii 300)
})

;; Community endorsements
(define-map endorsements { verification-id: uint, endorser: principal } {
  endorser: principal,
  endorsement-type: (string-ascii 30),
  approval: bool,
  notes: (string-ascii 300),
  endorsed-at: uint,
  endorser-credentials: (string-ascii 100)
})

;; Endorsement counts
(define-map endorsement-counts { verification-id: uint } {
  total-endorsements: uint,
  positive-endorsements: uint,
  negative-endorsements: uint
})

;; Authorized verifiers by community
(define-map community-verifiers { community: (string-ascii 50), verifier: principal } {
  is-authorized: bool,
  verifier-type: (string-ascii 30),
  credentials: (string-ascii 100),
  authorized-at: uint,
  authorized-by: principal
})

;; Cultural knowledge base
(define-map cultural-knowledge { community: (string-ascii 50), topic: (string-ascii 50) } {
  knowledge-text: (string-ascii 1000),
  contributor: principal,
  verified: bool,
  created-at: uint
})

;; Verification history
(define-map artwork-verifications { artwork-id: uint } (list 20 uint))
(define-map verifier-activity { verifier: principal } {
  total-verifications: uint,
  successful-verifications: uint,
  reputation-score: uint,
  last-activity: uint
})

;; Community reputation
(define-map community-reputation { community: (string-ascii 50) } {
  total-artworks: uint,
  verified-artworks: uint,
  reputation-score: uint,
  active-verifiers: uint
})

;; Sacred art restrictions
(define-map sacred-restrictions { community: (string-ascii 50) } {
  requires-elder-approval: bool,
  minimum-elder-endorsements: uint,
  restricted-seasons: (list 4 (string-ascii 20)),
  special-protocols: (string-ascii 300)
})

;; Public Functions

;; Submit verification request
(define-public (submit-verification-request
  (artwork-id uint)
  (cultural-community (string-ascii 50))
  (verification-type (string-ascii 30))
  (description (string-ascii 500))
  (evidence-hash (string-ascii 64)))
  (let (
    (verification-id (var-get next-verification-id))
    (current-time stacks-block-height)
    (deadline (+ current-time (var-get verification-period)))
  )
    ;; Validate parameters
    (asserts! (> artwork-id u0) ERR-INVALID-PARAMETERS)
    (asserts! (> (len cultural-community) u0) ERR-INVALID-PARAMETERS)
    (asserts! (> (len verification-type) u0) ERR-INVALID-PARAMETERS)
    (asserts! (> (len description) u0) ERR-INVALID-PARAMETERS)
    
    ;; Create verification request
    (map-set verification-requests verification-id {
      id: verification-id,
      artwork-id: artwork-id,
      requester: tx-sender,
      cultural-community: cultural-community,
      verification-type: verification-type,
      description: description,
      evidence-hash: evidence-hash,
      requested-at: current-time,
      status: "pending",
      deadline: deadline,
      final-decision: false,
      decision-reason: ""
    })
    
    ;; Initialize endorsement count
    (map-set endorsement-counts { verification-id: verification-id } {
      total-endorsements: u0,
      positive-endorsements: u0,
      negative-endorsements: u0
    })
    
    ;; Update artwork verification list
    (let ((current-list (default-to (list) (map-get? artwork-verifications { artwork-id: artwork-id }))))
      (map-set artwork-verifications { artwork-id: artwork-id }
        (unwrap-panic (as-max-len? (append current-list verification-id) u20)))
    )
    
    ;; Update counters
    (var-set next-verification-id (+ verification-id u1))
    (var-set total-verifications (+ (var-get total-verifications) u1))
    
    (print {
      event: "verification-request-submitted",
      verification-id: verification-id,
      artwork-id: artwork-id,
      requester: tx-sender,
      community: cultural-community,
      type: verification-type
    })
    
    (ok verification-id)
  )
)

;; Submit endorsement
(define-public (submit-endorsement
  (verification-id uint)
  (endorsement-type (string-ascii 30))
  (approval bool)
  (notes (string-ascii 300))
  (credentials (string-ascii 100)))
  (let (
    (verification (unwrap! (map-get? verification-requests verification-id) ERR-NOT-FOUND))
    (community (get cultural-community verification))
    (current-time stacks-block-height)
    (counts (unwrap! (map-get? endorsement-counts { verification-id: verification-id }) ERR-NOT-FOUND))
  )
    ;; Check authorization
    (asserts! (default-to false 
      (get is-authorized (map-get? community-verifiers { community: community, verifier: tx-sender })))
      ERR-NOT-AUTHORIZED)
    
    ;; Check if verification is still open
    (asserts! (is-eq (get status verification) "pending") ERR-VERIFICATION-CLOSED)
    (asserts! (<= current-time (get deadline verification)) ERR-VERIFICATION-CLOSED)
    
    ;; Check for duplicate endorsement
    (asserts! (is-none (map-get? endorsements { verification-id: verification-id, endorser: tx-sender }))
      ERR-DUPLICATE-ENDORSEMENT)
    
    ;; Record endorsement
    (map-set endorsements { verification-id: verification-id, endorser: tx-sender } {
      endorser: tx-sender,
      endorsement-type: endorsement-type,
      approval: approval,
      notes: notes,
      endorsed-at: current-time,
      endorser-credentials: credentials
    })
    
    ;; Update endorsement counts
    (let (
      (new-total (+ (get total-endorsements counts) u1))
      (new-positive (if approval (+ (get positive-endorsements counts) u1) (get positive-endorsements counts)))
      (new-negative (if approval (get negative-endorsements counts) (+ (get negative-endorsements counts) u1)))
    )
      (map-set endorsement-counts { verification-id: verification-id } {
        total-endorsements: new-total,
        positive-endorsements: new-positive,
        negative-endorsements: new-negative
      })
      
      ;; Check if minimum endorsements reached and auto-finalize
      (if (>= new-total (var-get min-endorsements))
        (try! (finalize-verification verification-id))
        true
      )
    )
    
    ;; Update verifier activity
    (let ((activity (default-to 
        { total-verifications: u0, successful-verifications: u0, reputation-score: u50, last-activity: u0 }
        (map-get? verifier-activity { verifier: tx-sender }))))
      (map-set verifier-activity { verifier: tx-sender } (merge activity {
        total-verifications: (+ (get total-verifications activity) u1),
        last-activity: current-time
      }))
    )
    
    (print {
      event: "endorsement-submitted",
      verification-id: verification-id,
      endorser: tx-sender,
      approval: approval,
      endorsement-type: endorsement-type
    })
    
    (ok true)
  )
)

;; Finalize verification
(define-public (finalize-verification (verification-id uint))
  (let (
    (verification (unwrap! (map-get? verification-requests verification-id) ERR-NOT-FOUND))
    (counts (unwrap! (map-get? endorsement-counts { verification-id: verification-id }) ERR-NOT-FOUND))
    (current-time stacks-block-height)
  )
    ;; Check if enough endorsements
    (asserts! (>= (get total-endorsements counts) (var-get min-endorsements)) ERR-INSUFFICIENT-ENDORSEMENTS)
    
    ;; Determine final decision
    (let (
      (positive-count (get positive-endorsements counts))
      (negative-count (get negative-endorsements counts))
      (final-decision (> positive-count negative-count))
      (decision-reason (if final-decision "Majority positive endorsements" "Majority negative endorsements"))
    )
      ;; Update verification request
      (map-set verification-requests verification-id (merge verification {
        status: (if final-decision "approved" "rejected"),
        final-decision: final-decision,
        decision-reason: decision-reason
      }))
      
      ;; Update community reputation
      (let ((community (get cultural-community verification)))
        (let ((reputation (default-to
          { total-artworks: u0, verified-artworks: u0, reputation-score: u50, active-verifiers: u0 }
          (map-get? community-reputation { community: community }))))
          (map-set community-reputation { community: community } (merge reputation {
            total-artworks: (+ (get total-artworks reputation) u1),
            verified-artworks: (if final-decision (+ (get verified-artworks reputation) u1) (get verified-artworks reputation))
          }))
        )
      )
      
      (print {
        event: "verification-finalized",
        verification-id: verification-id,
        artwork-id: (get artwork-id verification),
        final-decision: final-decision,
        positive-endorsements: positive-count,
        negative-endorsements: negative-count
      })
      
      (ok final-decision)
    )
  )
)

;; Authorize community verifier
(define-public (authorize-verifier
  (community (string-ascii 50))
  (verifier principal)
  (verifier-type (string-ascii 30))
  (credentials (string-ascii 100)))
  (let (
    (current-time stacks-block-height)
  )
    ;; Only contract owner can authorize for now
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    
    (map-set community-verifiers { community: community, verifier: verifier } {
      is-authorized: true,
      verifier-type: verifier-type,
      credentials: credentials,
      authorized-at: current-time,
      authorized-by: tx-sender
    })
    
    (print {
      event: "verifier-authorized",
      community: community,
      verifier: verifier,
      verifier-type: verifier-type
    })
    
    (ok true)
  )
)

;; Add cultural knowledge
(define-public (add-cultural-knowledge
  (community (string-ascii 50))
  (topic (string-ascii 50))
  (knowledge-text (string-ascii 1000)))
  (let (
    (current-time stacks-block-height)
  )
    ;; Check if authorized verifier for this community
    (asserts! (default-to false
      (get is-authorized (map-get? community-verifiers { community: community, verifier: tx-sender })))
      ERR-NOT-AUTHORIZED)
    
    (map-set cultural-knowledge { community: community, topic: topic } {
      knowledge-text: knowledge-text,
      contributor: tx-sender,
      verified: false,
      created-at: current-time
    })
    
    (print {
      event: "cultural-knowledge-added",
      community: community,
      topic: topic,
      contributor: tx-sender
    })
    
    (ok true)
  )
)

;; Set sacred restrictions
(define-public (set-sacred-restrictions
  (community (string-ascii 50))
  (requires-elder-approval bool)
  (minimum-elder-endorsements uint)
  (special-protocols (string-ascii 300)))
  (begin
    ;; Only contract owner can set restrictions for now
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    
    (map-set sacred-restrictions { community: community } {
      requires-elder-approval: requires-elder-approval,
      minimum-elder-endorsements: minimum-elder-endorsements,
      restricted-seasons: (list),
      special-protocols: special-protocols
    })
    
    (print {
      event: "sacred-restrictions-set",
      community: community,
      requires-elder-approval: requires-elder-approval
    })
    
    (ok true)
  )
)

;; Read-only functions

;; Get verification request
(define-read-only (get-verification-request (verification-id uint))
  (map-get? verification-requests verification-id)
)

;; Get endorsement
(define-read-only (get-endorsement (verification-id uint) (endorser principal))
  (map-get? endorsements { verification-id: verification-id, endorser: endorser })
)

;; Get endorsement counts
(define-read-only (get-endorsement-counts (verification-id uint))
  (map-get? endorsement-counts { verification-id: verification-id })
)

;; Check if authorized verifier
(define-read-only (is-authorized-verifier (community (string-ascii 50)) (verifier principal))
  (default-to false
    (get is-authorized (map-get? community-verifiers { community: community, verifier: verifier })))
)

;; Get verifier info
(define-read-only (get-verifier-info (community (string-ascii 50)) (verifier principal))
  (map-get? community-verifiers { community: community, verifier: verifier })
)

;; Get cultural knowledge
(define-read-only (get-cultural-knowledge (community (string-ascii 50)) (topic (string-ascii 50)))
  (map-get? cultural-knowledge { community: community, topic: topic })
)

;; Get artwork verifications
(define-read-only (get-artwork-verifications (artwork-id uint))
  (map-get? artwork-verifications { artwork-id: artwork-id })
)

;; Get verifier activity
(define-read-only (get-verifier-activity (verifier principal))
  (map-get? verifier-activity { verifier: verifier })
)

;; Get community reputation
(define-read-only (get-community-reputation (community (string-ascii 50)))
  (map-get? community-reputation { community: community })
)

;; Get sacred restrictions
(define-read-only (get-sacred-restrictions (community (string-ascii 50)))
  (map-get? sacred-restrictions { community: community })
)

;; Get total verifications
(define-read-only (get-total-verifications)
  (var-get total-verifications)
)

;; Get next verification ID
(define-read-only (get-next-verification-id)
  (var-get next-verification-id)
)

;; Get minimum endorsements required
(define-read-only (get-min-endorsements)
  (var-get min-endorsements)
)

;; title: cultural-verification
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

