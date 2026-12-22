;;; Offline tests for time parsing and the rollover decision.
;;; Run from the project root: deps tests/scheduler-test.fnl

(local time (require :birdcam.time))
(local {: plan} (require :birdcam.scheduler))
(local {: form-encode} (require :birdcam.utils))

(var failures 0)

(fn check [name ok? ?detail]
  (print (if ok? "PASS" "FAIL") name (if (and (not ok?) ?detail) (.. "-- " (tostring ?detail)) ""))
  (when (not ok?) (set failures (+ failures 1))))

;; time
(check "epoch" (= 0 (time.parse "1970-01-01T00:00:00Z")))
(check "known date" (= 1766361600 (time.parse "2025-12-22T00:00:00Z")))
(check "fractional seconds" (= 1766361600 (time.parse "2025-12-22T00:00:00.123Z")))
(check "positive offset" (= 1766361600 (time.parse "2025-12-22T01:00:00+01:00")))
(check "negative offset" (= 1766361600 (time.parse "2025-12-21T19:30:00-04:30")))
(check "leap day" (= 1709164800 (time.parse "2024-02-29T00:00:00Z")))
(check "garbage" (= nil (time.parse "yesterday")))
(check "nil" (= nil (time.parse nil)))
(check "round trip" (= 1766400000 (time.parse (time.format 1766400000))))

;; plan
(fn bcast [id start] {: id :snippet {:actualStartTime (time.format start)}})
(local now 1766400000)
(local chunk (* 12 3600))

(let [p (plan [] now chunk)]
  (check "nothing live -> start one" (and (= nil p.current) (= 0 (length p.expire)))))
(let [p (plan [(bcast :a (- now 3600))] now chunk)]
  (check "young broadcast kept" (= :a (?. p.current :id)))
  (check "remaining time" (= (- chunk 3600) p.remaining) p.remaining)
  (check "nothing expired" (= 0 (length p.expire))))
(let [p (plan [(bcast :a (- now chunk))] now chunk)]
  (check "old broadcast expired" (= :a (?. p.expire 1 :id)))
  (check "no current after expiry" (= nil p.current)))
(let [p (plan [(bcast :old (- now 7200)) (bcast :new (- now 60))] now chunk)]
  (check "two young: keep newest" (= :new (?. p.current :id)))
  (check "two young: expire other" (= :old (?. p.expire 1 :id))))
(let [p (plan [{:id :starting :snippet {}}] now chunk)]
  (check "liveStarting (no start time) kept" (= :starting (?. p.current :id))))

;; utils
(check "form-encode escapes" (= "q=a%20b%2Fc%26" (form-encode {:q "a b/c&"})))

(print (if (= failures 0) "all passed" (.. failures " failed")))
(os.exit (if (= failures 0) 0 1))
