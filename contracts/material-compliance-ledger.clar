;; title: material-compliance-ledger
;; version: 1.0.0
;; summary: Building materials certification and compliance tracking
;; description: Records manufacturer test certificates, validates regulatory approvals,
;;              tracks material batch numbers to projects, and flags expired certifications

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-data (err u103))
(define-constant err-expired (err u104))
(define-constant err-not-verified (err u105))
(define-constant err-already-exists (err u106))

;; Data Variables
(define-data-var manufacturer-id-nonce uint u0)
(define-data-var certificate-id-nonce uint u0)
(define-data-var batch-id-nonce uint u0)
(define-data-var project-id-nonce uint u0)

;; Data Maps

;; Manufacturer registry
(define-map manufacturers
  { manufacturer-id: uint }
  {
    owner: principal,
    company-name: (string-ascii 100),
    license-number: (string-ascii 100),
    location: (string-ascii 200),
    material-types: (string-ascii 200),
    verified: bool,
    active: bool,
    registered-at: uint
  }
)

;; Test certificates
(define-map certificates
  { certificate-id: uint }
  {
    manufacturer-id: uint,
    certificate-number: (string-ascii 100),
    material-type: (string-ascii 100),
    test-standard: (string-ascii 100),
    test-results: (string-ascii 500),
    testing-lab: (string-ascii 100),
    issue-date: uint,
    expiry-date: uint,
    certificate-hash: (buff 32),
    expired: bool,
    valid: bool
  }
)

;; Material batches
(define-map batches
  { batch-id: uint }
  {
    certificate-id: uint,
    manufacturer-id: uint,
    batch-number: (string-ascii 100),
    material-name: (string-ascii 100),
    quantity: uint,
    unit: (string-ascii 20),
    production-date: uint,
    quality-grade: (string-ascii 50),
    batch-hash: (buff 32),
    in-use: bool
  }
)

;; Construction projects
(define-map projects
  { project-id: uint }
  {
    project-name: (string-ascii 200),
    location: (string-ascii 200),
    contractor: principal,
    building-authority: principal,
    start-date: uint,
    status: (string-ascii 50),
    created-at: uint
  }
)

;; Batch-to-project linkage
(define-map batch-project-links
  { batch-id: uint, project-id: uint }
  {
    linked-at: uint,
    verified-by: principal,
    installation-date: uint,
    location-in-project: (string-ascii 200)
  }
)

;; Inspection records
(define-map inspections
  { batch-id: uint, inspector: principal }
  {
    inspection-date: uint,
    inspection-result: (string-ascii 50),
    compliance-status: bool,
    notes: (string-ascii 500),
    report-hash: (buff 32)
  }
)

;; Regulatory approvals
(define-map regulatory-approvals
  { certificate-id: uint }
  {
    approval-authority: (string-ascii 100),
    approval-number: (string-ascii 100),
    approval-date: uint,
    standards-met: (string-ascii 200),
    approved: bool
  }
)

;; Authorized inspectors
(define-map authorized-inspectors
  { inspector: principal }
  {
    name: (string-ascii 100),
    license-number: (string-ascii 100),
    specialization: (string-ascii 100),
    active: bool
  }
)

;; Public Functions

;; Register a manufacturer
(define-public (register-manufacturer
    (company-name (string-ascii 100))
    (license-number (string-ascii 100))
    (location (string-ascii 200))
    (material-types (string-ascii 200)))
  (let
    (
      (new-id (+ (var-get manufacturer-id-nonce) u1))
    )
    (asserts! (> (len company-name) u0) err-invalid-data)
    (asserts! (> (len license-number) u0) err-invalid-data)
    
    (map-set manufacturers
      { manufacturer-id: new-id }
      {
        owner: tx-sender,
        company-name: company-name,
        license-number: license-number,
        location: location,
        material-types: material-types,
        verified: false,
        active: true,
        registered-at: stacks-block-height
      }
    )
    
    (var-set manufacturer-id-nonce new-id)
    (ok new-id)
  )
)

;; Issue a test certificate
(define-public (issue-certificate
    (manufacturer-id uint)
    (certificate-number (string-ascii 100))
    (material-type (string-ascii 100))
    (test-standard (string-ascii 100))
    (test-results (string-ascii 500))
    (testing-lab (string-ascii 100))
    (issue-date uint)
    (expiry-date uint)
    (certificate-hash (buff 32)))
  (let
    (
      (new-cert-id (+ (var-get certificate-id-nonce) u1))
      (mfr (unwrap! (map-get? manufacturers { manufacturer-id: manufacturer-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get owner mfr)) err-unauthorized)
    (asserts! (get verified mfr) err-not-verified)
    (asserts! (> (len certificate-number) u0) err-invalid-data)
    (asserts! (> expiry-date issue-date) err-invalid-data)
    
    (map-set certificates
      { certificate-id: new-cert-id }
      {
        manufacturer-id: manufacturer-id,
        certificate-number: certificate-number,
        material-type: material-type,
        test-standard: test-standard,
        test-results: test-results,
        testing-lab: testing-lab,
        issue-date: issue-date,
        expiry-date: expiry-date,
        certificate-hash: certificate-hash,
        expired: false,
        valid: true
      }
    )
    
    (var-set certificate-id-nonce new-cert-id)
    (ok new-cert-id)
  )
)

;; Record a material batch
(define-public (record-batch
    (certificate-id uint)
    (batch-number (string-ascii 100))
    (material-name (string-ascii 100))
    (quantity uint)
    (unit (string-ascii 20))
    (production-date uint)
    (quality-grade (string-ascii 50))
    (batch-hash (buff 32)))
  (let
    (
      (new-batch-id (+ (var-get batch-id-nonce) u1))
      (cert (unwrap! (map-get? certificates { certificate-id: certificate-id }) err-not-found))
      (mfr (unwrap! (map-get? manufacturers { manufacturer-id: (get manufacturer-id cert) }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get owner mfr)) err-unauthorized)
    (asserts! (get valid cert) err-invalid-data)
    (asserts! (not (get expired cert)) err-expired)
    (asserts! (> quantity u0) err-invalid-data)
    
    (map-set batches
      { batch-id: new-batch-id }
      {
        certificate-id: certificate-id,
        manufacturer-id: (get manufacturer-id cert),
        batch-number: batch-number,
        material-name: material-name,
        quantity: quantity,
        unit: unit,
        production-date: production-date,
        quality-grade: quality-grade,
        batch-hash: batch-hash,
        in-use: false
      }
    )
    
    (var-set batch-id-nonce new-batch-id)
    (ok new-batch-id)
  )
)

;; Register a construction project
(define-public (register-project
    (project-name (string-ascii 200))
    (location (string-ascii 200))
    (building-authority principal)
    (start-date uint))
  (let
    (
      (new-project-id (+ (var-get project-id-nonce) u1))
    )
    (asserts! (> (len project-name) u0) err-invalid-data)
    (asserts! (> (len location) u0) err-invalid-data)
    
    (map-set projects
      { project-id: new-project-id }
      {
        project-name: project-name,
        location: location,
        contractor: tx-sender,
        building-authority: building-authority,
        start-date: start-date,
        status: "active",
        created-at: stacks-block-height
      }
    )
    
    (var-set project-id-nonce new-project-id)
    (ok new-project-id)
  )
)

;; Link batch to project
(define-public (link-to-project
    (batch-id uint)
    (project-id uint)
    (installation-date uint)
    (location-in-project (string-ascii 200)))
  (let
    (
      (batch (unwrap! (map-get? batches { batch-id: batch-id }) err-not-found))
      (project (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
      (cert (unwrap! (map-get? certificates { certificate-id: (get certificate-id batch) }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get contractor project)) err-unauthorized)
    (asserts! (not (get expired cert)) err-expired)
    (asserts! (get valid cert) err-invalid-data)
    
    (map-set batch-project-links
      { batch-id: batch-id, project-id: project-id }
      {
        linked-at: stacks-block-height,
        verified-by: tx-sender,
        installation-date: installation-date,
        location-in-project: location-in-project
      }
    )
    
    (map-set batches
      { batch-id: batch-id }
      (merge batch { in-use: true })
    )
    
    (ok true)
  )
)

;; Record inspection
(define-public (record-inspection
    (batch-id uint)
    (inspection-result (string-ascii 50))
    (compliance-status bool)
    (notes (string-ascii 500))
    (report-hash (buff 32)))
  (let
    (
      (batch (unwrap! (map-get? batches { batch-id: batch-id }) err-not-found))
      (inspector-data (unwrap! (map-get? authorized-inspectors { inspector: tx-sender }) err-unauthorized))
    )
    (asserts! (get active inspector-data) err-unauthorized)
    
    (map-set inspections
      { batch-id: batch-id, inspector: tx-sender }
      {
        inspection-date: stacks-block-height,
        inspection-result: inspection-result,
        compliance-status: compliance-status,
        notes: notes,
        report-hash: report-hash
      }
    )
    
    (ok true)
  )
)

;; Add regulatory approval
(define-public (add-regulatory-approval
    (certificate-id uint)
    (approval-authority (string-ascii 100))
    (approval-number (string-ascii 100))
    (approval-date uint)
    (standards-met (string-ascii 200)))
  (let
    (
      (cert (unwrap! (map-get? certificates { certificate-id: certificate-id }) err-not-found))
    )
    (asserts! (> (len approval-authority) u0) err-invalid-data)
    (asserts! (> (len approval-number) u0) err-invalid-data)
    
    (map-set regulatory-approvals
      { certificate-id: certificate-id }
      {
        approval-authority: approval-authority,
        approval-number: approval-number,
        approval-date: approval-date,
        standards-met: standards-met,
        approved: true
      }
    )
    
    (ok true)
  )
)

;; Flag expired certificate
(define-public (flag-expiry (certificate-id uint) (current-date uint))
  (let
    (
      (cert (unwrap! (map-get? certificates { certificate-id: certificate-id }) err-not-found))
    )
    (asserts! (>= current-date (get expiry-date cert)) err-invalid-data)
    
    (map-set certificates
      { certificate-id: certificate-id }
      (merge cert { expired: true, valid: false })
    )
    
    (ok true)
  )
)

;; Verify manufacturer
(define-public (verify-manufacturer (manufacturer-id uint))
  (let
    (
      (mfr (unwrap! (map-get? manufacturers { manufacturer-id: manufacturer-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set manufacturers
      { manufacturer-id: manufacturer-id }
      (merge mfr { verified: true })
    )
    
    (ok true)
  )
)

;; Authorize inspector
(define-public (authorize-inspector
    (inspector principal)
    (name (string-ascii 100))
    (license-number (string-ascii 100))
    (specialization (string-ascii 100)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> (len name) u0) err-invalid-data)
    
    (map-set authorized-inspectors
      { inspector: inspector }
      {
        name: name,
        license-number: license-number,
        specialization: specialization,
        active: true
      }
    )
    
    (ok true)
  )
)

;; Read-only Functions

;; Get manufacturer details
(define-read-only (get-manufacturer (manufacturer-id uint))
  (ok (map-get? manufacturers { manufacturer-id: manufacturer-id }))
)

;; Get certificate details
(define-read-only (get-certificate (certificate-id uint))
  (ok (map-get? certificates { certificate-id: certificate-id }))
)

;; Get batch details
(define-read-only (get-batch (batch-id uint))
  (ok (map-get? batches { batch-id: batch-id }))
)

;; Get project details
(define-read-only (get-project (project-id uint))
  (ok (map-get? projects { project-id: project-id }))
)

;; Verify compliance status
(define-read-only (verify-compliance (batch-id uint))
  (let
    (
      (batch (unwrap! (map-get? batches { batch-id: batch-id }) err-not-found))
      (cert (unwrap! (map-get? certificates { certificate-id: (get certificate-id batch) }) err-not-found))
      (mfr (unwrap! (map-get? manufacturers { manufacturer-id: (get manufacturer-id batch) }) err-not-found))
    )
    (ok {
      compliant: (and (get valid cert) (not (get expired cert)) (get verified mfr)),
      certificate-valid: (get valid cert),
      not-expired: (not (get expired cert)),
      manufacturer-verified: (get verified mfr)
    })
  )
)

;; Get material history
(define-read-only (get-material-history (batch-id uint))
  (let
    (
      (batch (unwrap! (map-get? batches { batch-id: batch-id }) err-not-found))
      (cert (unwrap! (map-get? certificates { certificate-id: (get certificate-id batch) }) err-not-found))
      (mfr (unwrap! (map-get? manufacturers { manufacturer-id: (get manufacturer-id batch) }) err-not-found))
    )
    (ok {
      batch: batch,
      certificate: cert,
      manufacturer: mfr,
      in-use: (get in-use batch)
    })
  )
)

;; Get batch-project link
(define-read-only (get-batch-project-link (batch-id uint) (project-id uint))
  (ok (map-get? batch-project-links { batch-id: batch-id, project-id: project-id }))
)

;; Get inspection record
(define-read-only (get-inspection (batch-id uint) (inspector principal))
  (ok (map-get? inspections { batch-id: batch-id, inspector: inspector }))
)

;; Get regulatory approval
(define-read-only (get-regulatory-approval (certificate-id uint))
  (ok (map-get? regulatory-approvals { certificate-id: certificate-id }))
)

;; Check inspector authorization
(define-read-only (is-inspector-authorized (inspector principal))
  (match (map-get? authorized-inspectors { inspector: inspector })
    inspector-data (ok (get active inspector-data))
    (ok false)
  )
)

;; Get contract statistics
(define-read-only (get-contract-stats)
  (ok {
    total-manufacturers: (var-get manufacturer-id-nonce),
    total-certificates: (var-get certificate-id-nonce),
    total-batches: (var-get batch-id-nonce),
    total-projects: (var-get project-id-nonce)
  })
)

