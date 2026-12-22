;;; Tests for birdcam.https. Needs network access (googleapis.com, badssl.com).
;;; Run from the project root: deps tests/https-test.fnl

(local https (require :birdcam.https))

(var failures 0)

(fn check [name ok? ?detail]
  (print (if ok? "PASS" "FAIL") name (if (and (not ok?) ?detail) (.. "-- " (tostring ?detail)) ""))
  (when (not ok?) (set failures (+ failures 1))))

(fn raises? [pattern f]
  (case (pcall f)
    (true _) (values false "no error raised")
    (false err) (values (not= nil (string.find (tostring err) pattern)) err)))

;; hostname matching (offline)
(let [m https._host-matches?]
  (check "exact name" (m "www.googleapis.com" "www.googleapis.com"))
  (check "case-insensitive" (m "WWW.GoogleAPIs.com" "www.googleapis.com"))
  (check "wildcard one label" (m "*.googleapis.com" "www.googleapis.com"))
  (check "wildcard not two labels" (not (m "*.googleapis.com" "a.b.googleapis.com")))
  (check "wildcard not bare domain" (not (m "*.googleapis.com" "googleapis.com")))
  (check "wildcard not TLD-only" (not (m "*.com" "example.com")))
  (check "no suffix trickery" (not (m "*.googleapis.com" "evilgoogleapis.com")))
  (check "different host" (not (m "example.com" "example.org"))))

;; real connections
(let [res (https.request-json
           :GET "https://www.googleapis.com/discovery/v1/apis?name=youtube&preferred=true")]
  (check "GET googleapis 200" (= res.status 200) res.status)
  (check "JSON decoded" (= (?. res.data :items 1 :id) "youtube:v3") res.body))

(let [res (https.request-json
           :POST "https://www.googleapis.com/youtube/v3/liveBroadcasts?part=snippet"
           {:json {:snippet {:title "test"}}})]
  (check "unauthenticated POST returns 401 without raising" (= res.status 401) res.status)
  (check "error body decoded" (= (?. res.data :error :code) 401) res.body))

(check "rejects self-signed cert"
       (raises? "certificate verify failed"
                #(https.request :GET "https://self-signed.badssl.com/")))
(check "rejects expired cert"
       (raises? "certificate" #(https.request :GET "https://expired.badssl.com/")))
(check "rejects untrusted root"
       (raises? "certificate" #(https.request :GET "https://untrusted-root.badssl.com/")))
(check "rejects cert for wrong host"
       (raises? "certificate is not valid for wrong.host.badssl.com"
                #(https.request :GET "https://wrong.host.badssl.com/")))
(check "refuses plain http"
       (raises? "refusing non%-https" #(https.request :GET "http://example.com/")))

(print (if (= failures 0) "all passed" (.. failures " failed")))
(os.exit (if (= failures 0) 0 1))
