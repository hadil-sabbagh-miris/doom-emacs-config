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

(defmacro +ghostel-test--with-session (spec &rest body)
  "Run BODY with a temp ghostel buffer bound to `buf'.
SPEC is a plist accepting :identity and :dir."
  (declare (indent 1))
  `(let ((buf (generate-new-buffer " *ghostel-test*")))
     (unwind-protect
         (with-current-buffer buf
           (setq major-mode 'ghostel-mode)
           (setq-local ghostel-identity (plist-get ,spec :identity))
           (setq-local default-directory
                       (or (plist-get ,spec :dir) default-directory))
           ,@body)
       (kill-buffer buf))))

(ert-deftest +ghostel-space-of/prefers-the-agent-project-dir ()
  (+ghostel-test--with-session '(:identity ((project-root . "/tmp/from-identity/")))
    (let ((+ghostel-agent-lookup-function
           (lambda () (list (list :buffer buf :root "/tmp/from-agent"
                                  :blocked nil :last-used 0)))))
      (should (equal (+ghostel--normalize-root "/tmp/from-agent")
                     (+ghostel-space-of buf))))))

(ert-deftest +ghostel-space-of/falls-back-to-identity-project-root ()
  (+ghostel-test--with-session
      (list :identity (list (cons 'project-root
                                  (+ghostel--normalize-root "/tmp/from-identity"))))
    (let ((+ghostel-agent-lookup-function nil))
      (should (equal (+ghostel--normalize-root "/tmp/from-identity")
                     (+ghostel-space-of buf))))))

(ert-deftest +ghostel-space-of/falls-back-to-default-directory-project ()
  (+ghostel-test--with-session '(:identity ((kind . term)) :dir "/tmp/nowhere/")
    (let ((+ghostel-agent-lookup-function nil))
      (cl-letf (((symbol-function '+ghostel--project-root)
                 (lambda (_dir) "/tmp/from-project")))
        (should (equal (+ghostel--normalize-root "/tmp/from-project")
                       (+ghostel-space-of buf)))))))

(ert-deftest +ghostel-space-of/returns-nil-when-nothing-resolves ()
  (+ghostel-test--with-session '(:identity nil)
    (let ((+ghostel-agent-lookup-function nil))
      (cl-letf (((symbol-function '+ghostel--project-root)
                 (lambda (_dir) nil)))
        (should-not (+ghostel-space-of buf))))))

(ert-deftest +ghostel-space-of/returns-nil-for-a-dead-buffer ()
  (let ((buf (generate-new-buffer " *ghostel-dead*")))
    (kill-buffer buf)
    (should-not (+ghostel-space-of buf))))

(ert-deftest +ghostel-session-buffers/keeps-only-ghostel-mode ()
  (+ghostel-test--with-session '(:identity nil)
    (let ((plain (generate-new-buffer " *plain*")))
      (unwind-protect
          (should (equal (list buf)
                         (+ghostel-session-buffers (list buf plain))))
        (kill-buffer plain)))))

(ert-deftest +ghostel-spaces/dedupes-roots ()
  (let ((a (generate-new-buffer " *g1*"))
        (b (generate-new-buffer " *g2*")))
    (unwind-protect
        (let ((+ghostel-agent-lookup-function nil)
              (root (+ghostel--normalize-root "/tmp/same")))
          (dolist (x (list a b))
            (with-current-buffer x
              (setq major-mode 'ghostel-mode)
              (setq-local ghostel-identity (list (cons 'project-root root)))))
          (should (equal (list root) (+ghostel-spaces (list a b)))))
      (kill-buffer a) (kill-buffer b))))

(ert-deftest +ghostel-sessions-in/filters-by-space ()
  (let ((a (generate-new-buffer " *g1*"))
        (b (generate-new-buffer " *g2*")))
    (unwind-protect
        (let ((+ghostel-agent-lookup-function nil))
          (with-current-buffer a
            (setq major-mode 'ghostel-mode)
            (setq-local ghostel-identity
                        `((project-root . ,(+ghostel--normalize-root "/tmp/one")))))
          (with-current-buffer b
            (setq major-mode 'ghostel-mode)
            (setq-local ghostel-identity
                        `((project-root . ,(+ghostel--normalize-root "/tmp/two")))))
          (should (equal (list a) (+ghostel-sessions-in "/tmp/one" (list a b))))
          (should (equal (list b) (+ghostel-sessions-in "/tmp/two" (list a b)))))
      (kill-buffer a) (kill-buffer b))))

(provide 'ghostel-core-test)
