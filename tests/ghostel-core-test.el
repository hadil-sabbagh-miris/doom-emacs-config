;;; ghostel-core-test.el --- tests for +ghostel-core -*- lexical-binding: t; -*-
(require 'ert)

(ert-deftest +ghostel-normalize-root/adds-trailing-slash ()
  (should (string-suffix-p "/" (+ghostel--normalize-root "/tmp/foo"))))

(ert-deftest +ghostel-normalize-root/is-idempotent ()
  (let ((once (+ghostel--normalize-root "/tmp/foo")))
    (should (equal once (+ghostel--normalize-root once)))))

(ert-deftest +ghostel-normalize-root/abbreviates-home ()
  (let ((home (expand-file-name "~/")))
    (should (equal "~/projects/x/"
                   (+ghostel--normalize-root (concat home "projects/x"))))))

(ert-deftest +ghostel-space-label/without-branch-is-basename ()
  (let ((+ghostel--branch-cache (make-hash-table :test #'equal)))
    (puthash (+ghostel--normalize-root "/tmp/aqua.git_develop") nil
             +ghostel--branch-cache)
    (should (equal "aqua.git_develop"
                   (+ghostel-space-label "/tmp/aqua.git_develop")))))

(ert-deftest +ghostel-space-label/with-branch-appends-it ()
  (let ((+ghostel--branch-cache (make-hash-table :test #'equal)))
    (puthash (+ghostel--normalize-root "/tmp/aqua.git_portal-roles")
             "hgs/feature/portal-roles" +ghostel--branch-cache)
    (should (equal "aqua.git_portal-roles  hgs/feature/portal-roles"
                   (+ghostel-space-label "/tmp/aqua.git_portal-roles")))))

(ert-deftest +ghostel-space-branch/is-memoized ()
  (let ((+ghostel--branch-cache (make-hash-table :test #'equal))
        (calls 0))
    (cl-letf (((symbol-function '+ghostel--branch-read)
               (lambda (_root) (setq calls (1+ calls)) "main")))
      (should (equal "main" (+ghostel-space-branch "/tmp/x")))
      (should (equal "main" (+ghostel-space-branch "/tmp/x")))
      (should (= 1 calls)))))

(ert-deftest +ghostel-space-branch/caches-nil-results ()
  (let ((+ghostel--branch-cache (make-hash-table :test #'equal))
        (calls 0))
    (cl-letf (((symbol-function '+ghostel--branch-read)
               (lambda (_root) (setq calls (1+ calls)) nil)))
      (should-not (+ghostel-space-branch "/tmp/x"))
      (should-not (+ghostel-space-branch "/tmp/x"))
      (should (= 1 calls)))))

(ert-deftest +ghostel-branch-cache-clear/forces-a-reread ()
  (let ((+ghostel--branch-cache (make-hash-table :test #'equal))
        (calls 0))
    (cl-letf (((symbol-function '+ghostel--branch-read)
               (lambda (_root) (setq calls (1+ calls)) "main")))
      (+ghostel-space-branch "/tmp/x")
      (+ghostel-branch-cache-clear)
      (+ghostel-space-branch "/tmp/x")
      (should (= 2 calls)))))

(ert-deftest +ghostel-name-prefill/uses-basename ()
  (should (equal "aqua.git_develop"
                 (+ghostel-name-prefill "/tmp/aqua.git_develop"))))

(ert-deftest +ghostel-name-prefill/falls-back-to-shell ()
  (should (equal "shell" (+ghostel-name-prefill nil))))

(ert-deftest +ghostel-branch-read/degrades-to-nil-when-git-signals ()
  (cl-letf (((symbol-function 'process-file)
             (lambda (&rest _) (error "no git"))))
    (should-not (+ghostel--branch-read "/tmp"))))

(provide 'ghostel-core-test)
