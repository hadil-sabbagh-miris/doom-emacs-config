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

(ert-deftest +ghostel-branch-read/never-spawns-for-a-remote-root ()
  "A remote root must not reach `process-file'.
`ignore-errors' would swallow a TRAMP failure but cannot prevent the
blocking round trip, so the assertion is on the spawn, not the result:
the stub records the call (and signals, in case the flag is ever the
thing that regresses)."
  (let ((spawned nil))
    (cl-letf (((symbol-function 'process-file)
               (lambda (&rest _) (setq spawned t) (error "spawned"))))
      (should-not (+ghostel--branch-read "/ssh:host:/tmp/"))
      (should-not spawned))))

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

(defun +ghostel-test--agent (buffer root blocked last-used)
  (list :buffer buffer :root root :blocked blocked :last-used last-used))

(ert-deftest +ghostel-agent-blocked-p/normalizes-to-a-boolean ()
  (should (eq t (+ghostel-agent-blocked-p
                 (+ghostel-test--agent nil "/tmp/x" '(diff) 0))))
  (should (eq nil (+ghostel-agent-blocked-p
                   (+ghostel-test--agent nil "/tmp/x" nil 0)))))

(ert-deftest +ghostel-agents-in/matches-on-normalized-root ()
  (let ((+ghostel-agent-lookup-function
         (lambda () (list (+ghostel-test--agent nil "/tmp/one" nil 0)
                          (+ghostel-test--agent nil "/tmp/two" nil 0)))))
    (should (= 1 (length (+ghostel-agents-in "/tmp/one/"))))
    (should (equal "/tmp/one"
                   (plist-get (car (+ghostel-agents-in "/tmp/one")) :root)))))

(ert-deftest +ghostel-agents-sorted/puts-blocked-agents-first ()
  (let* ((idle (+ghostel-test--agent nil "/tmp/a" nil 100))
         (blocked (+ghostel-test--agent nil "/tmp/b" '(diff) 1))
         (sorted (+ghostel-agents-sorted (list idle blocked))))
    (should (equal blocked (car sorted)))))

(ert-deftest +ghostel-agents-sorted/then-orders-by-recency ()
  (let* ((old (+ghostel-test--agent nil "/tmp/a" nil 10))
         (new (+ghostel-test--agent nil "/tmp/b" nil 900))
         (sorted (+ghostel-agents-sorted (list old new))))
    (should (equal new (car sorted)))))

(ert-deftest +ghostel-agents-sorted/does-not-mutate-its-argument ()
  (let* ((a (+ghostel-test--agent nil "/tmp/a" nil 1))
         (b (+ghostel-test--agent nil "/tmp/b" nil 2))
         (input (list a b)))
    (+ghostel-agents-sorted input)
    (should (equal (list a b) input))))

(ert-deftest +ghostel-agents-sorted/tolerates-a-missing-timestamp ()
  (let* ((none (+ghostel-test--agent nil "/tmp/a" nil nil))
         (some (+ghostel-test--agent nil "/tmp/b" nil 5)))
    (should (equal some (car (+ghostel-agents-sorted (list none some)))))))

(ert-deftest +ghostel-session-name/strips-surrounding-asterisks ()
  (+ghostel-test--with-session '(:identity nil)
    (rename-buffer "*services*" t)
    (should (equal "services" (+ghostel-session-name buf)))))

(ert-deftest +ghostel-session-name/leaves-a-plain-name-alone ()
  (+ghostel-test--with-session '(:identity nil)
    (rename-buffer "services" t)
    (should (equal "services" (+ghostel-session-name buf)))))

(ert-deftest +ghostel-session-name/keeps-the-uniquifying-suffix ()
  "`generate-new-buffer-name' produces `*services*<2>' for a duplicate name.
The `<2>' is the only thing distinguishing the two tabs, so it stays; only
the asterisks go."
  (+ghostel-test--with-session '(:identity nil)
    (rename-buffer "*services*<2>" t)
    (should (equal "services<2>" (+ghostel-session-name buf)))))

(ert-deftest +ghostel-session-name/returns-an-unmatched-name-verbatim ()
  (+ghostel-test--with-session '(:identity nil)
    (rename-buffer "*half-open" t)
    (should (equal "*half-open" (+ghostel-session-name buf)))))

(ert-deftest +ghostel-tab-label/marks-a-blocked-agent ()
  (+ghostel-test--with-session '(:identity nil)
    (rename-buffer "*prod*" t)
    (let ((+ghostel-agent-lookup-function
           (lambda () (list (+ghostel-test--agent buf "/tmp/x" '(diff) 0)))))
      (should (equal (concat "prod " +ghostel-blocked-marker)
                     (+ghostel-tab-label buf))))))

(ert-deftest +ghostel-tab-label/leaves-an-unblocked-session-bare ()
  (+ghostel-test--with-session '(:identity nil)
    (rename-buffer "*prod*" t)
    (let ((+ghostel-agent-lookup-function nil))
      (should (equal "prod" (+ghostel-tab-label buf))))))

(ert-deftest +ghostel-space-candidate/counts-sessions-and-agents ()
  (+ghostel-test--with-session
      (list :identity (list (cons 'project-root
                                  (+ghostel--normalize-root "/tmp/aqua.git_develop"))))
    (let ((+ghostel-agent-lookup-function
           (lambda () (list (+ghostel-test--agent buf "/tmp/aqua.git_develop"
                                                  '(diff) 0))))
          (+ghostel--branch-cache (make-hash-table :test #'equal)))
      (puthash (+ghostel--normalize-root "/tmp/aqua.git_develop") "develop"
               +ghostel--branch-cache)
      (let ((line (+ghostel-space-candidate "/tmp/aqua.git_develop" (list buf))))
        (should (string-prefix-p +ghostel-blocked-marker line))
        (should (string-match-p "aqua.git_develop  develop" line))
        (should (string-match-p "1 session" line))
        (should (string-match-p "1 agent" line))))))

(ert-deftest +ghostel-space-candidate/omits-the-agent-clause-when-there-are-none ()
  (+ghostel-test--with-session
      (list :identity (list (cons 'project-root
                                  (+ghostel--normalize-root "/tmp/plain"))))
    (let ((+ghostel-agent-lookup-function nil)
          (+ghostel--branch-cache (make-hash-table :test #'equal)))
      (puthash (+ghostel--normalize-root "/tmp/plain") nil +ghostel--branch-cache)
      (let ((line (+ghostel-space-candidate "/tmp/plain" (list buf))))
        (should-not (string-match-p "agent" line))
        (should (string-match-p "1 session" line))))))

(ert-deftest +ghostel-agent-candidate/shows-space-and-buffer ()
  (+ghostel-test--with-session '(:identity nil)
    (rename-buffer "*claude-code[develop]*" t)
    (let ((+ghostel--branch-cache (make-hash-table :test #'equal)))
      (puthash (+ghostel--normalize-root "/tmp/aqua.git_develop") "develop"
               +ghostel--branch-cache)
      (let ((line (+ghostel-agent-candidate
                   (+ghostel-test--agent buf "/tmp/aqua.git_develop" nil 0))))
        (should (string-match-p "aqua.git_develop" line))
        (should (string-match-p "claude-code\\[develop\\]" line))))))

(ert-deftest +ghostel-mru-push/puts-the-buffer-first ()
  (let ((a (generate-new-buffer " *a*")) (b (generate-new-buffer " *b*")))
    (unwind-protect
        (should (equal (list b a) (+ghostel-mru-push b (list a))))
      (kill-buffer a) (kill-buffer b))))

(ert-deftest +ghostel-mru-push/dedupes-a-revisit ()
  (let ((a (generate-new-buffer " *a*")) (b (generate-new-buffer " *b*")))
    (unwind-protect
        (should (equal (list a b) (+ghostel-mru-push a (list b a))))
      (kill-buffer a) (kill-buffer b))))

(ert-deftest +ghostel-mru-push/drops-dead-buffers ()
  (let ((a (generate-new-buffer " *a*"))
        (b (generate-new-buffer " *b*"))
        (dead (generate-new-buffer " *dead*")))
    (kill-buffer dead)
    (unwind-protect
        (should (equal (list a b) (+ghostel-mru-push a (list dead b))))
      (kill-buffer a) (kill-buffer b))))

(ert-deftest +ghostel-mru-previous/returns-the-second-entry ()
  (let ((a (generate-new-buffer " *a*")) (b (generate-new-buffer " *b*")))
    (unwind-protect
        (should (equal b (+ghostel-mru-previous (list a b))))
      (kill-buffer a) (kill-buffer b))))

(ert-deftest +ghostel-mru-previous/returns-nil-with-only-one-entry ()
  (let ((a (generate-new-buffer " *a*")))
    (unwind-protect
        (should-not (+ghostel-mru-previous (list a)))
      (kill-buffer a))))

(ert-deftest +ghostel-mru-previous/skips-a-dead-second-entry ()
  (let ((a (generate-new-buffer " *a*"))
        (b (generate-new-buffer " *b*"))
        (dead (generate-new-buffer " *dead*")))
    (kill-buffer dead)
    (unwind-protect
        (should (equal b (+ghostel-mru-previous (list a dead b))))
      (kill-buffer a) (kill-buffer b))))

;;; Buffer-name namespacing
;;
;; Regression: a session named "doom 2" produced the buffer `*doom 2*', which
;; matched Doom's own popup rule "^\\*\\(?:doom \\|Pp E\\)" and was displayed
;; as a four-line popup at the bottom of the frame with `(select . ignore)'.
;; The namespace prefix keeps user-chosen text off that `^\*' anchor.

(ert-deftest +ghostel-buffer-name/namespaces-the-session-name ()
  (should (equal "*ghostel:services*" (+ghostel-buffer-name "services"))))

(ert-deftest +ghostel-buffer-name/does-not-collide-with-doom-popup-rule ()
  ;; The exact name from the reported failure.
  (let ((name (+ghostel-buffer-name "doom 2")))
    (should-not (string-match-p "\\`\\*\\(?:doom \\|Pp E\\)" name))))

(ert-deftest +ghostel-session-name/strips-the-namespace ()
  (+ghostel-test--with-session '(:identity nil)
    (rename-buffer (+ghostel-buffer-name "doom 2") t)
    (should (equal "doom 2" (+ghostel-session-name buf)))))

(ert-deftest +ghostel-session-name/strips-the-namespace-keeping-disambiguator ()
  (+ghostel-test--with-session '(:identity nil)
    (rename-buffer (concat (+ghostel-buffer-name "doom 2") "<2>") t)
    (should (equal "doom 2<2>" (+ghostel-session-name buf)))))

(ert-deftest +ghostel-session-name/still-handles-an-unprefixed-agent-buffer ()
  ;; Agent buffers are not created by this feature and carry no prefix.
  (+ghostel-test--with-session '(:identity nil)
    (rename-buffer "*claude-code[doom]*" t)
    (should (equal "claude-code[doom]" (+ghostel-session-name buf)))))

(provide 'ghostel-core-test)
