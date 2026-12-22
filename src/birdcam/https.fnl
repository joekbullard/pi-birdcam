;;; HTTPS client with certificate verification, built on luasec + luasocket.
;;;
;;; luasec's own `ssl.https` module defaults to `verify = "none"` (accepts any
;;; certificate) and never checks that the certificate was issued for the
;;; host being contacted. This module always does both:
;;;   1. the certificate chain must verify against the system CA bundle;
;;;   2. the requested hostname must match one of the certificate's names.
;;;
;;; Usage:
;;;   (local https (require :birdcam.https))
;;;   (https.request :GET "https://example.com/")
;;;   ;; => {:status 200 :headers {...} :body "..."}
;;;   (https.request-json :POST url {:headers {:authorization "Bearer ..."}
;;;                                  :json {:some "data"}})
;;;   ;; => {:status 200 :headers {...} :body "..." :data <decoded JSON>}
;;;
;;; Both functions raise an error on network/TLS failures (including a bad
;;; certificate). Any HTTP response, including 4xx/5xx, is returned normally;
;;; check `:status`.

(local socket (require :socket))
(local http (require :socket.http))
(local ltn12 (require :ltn12))
(local ssl (require :ssl))
(local json (require :io.gitlab.andreyorst.json))

(local M {:timeout 30}) ; seconds, per socket operation

;;; CA bundle

(local ca-candidates
  ["/etc/ssl/certs/ca-certificates.crt" ; Debian, Raspberry Pi OS, NixOS
   "/etc/ssl/cert.pem"                  ; Alpine, macOS
   "/etc/pki/tls/certs/ca-bundle.crt"]) ; Fedora

(fn file-exists? [path]
  (case (io.open path)
    f (do (f:close) true)
    _ false))

(var cafile nil)

(fn find-cafile []
  "SSL_CERT_FILE if set, else the first system CA bundle that exists."
  (when (not cafile)
    (set cafile
         (or (case (os.getenv :SSL_CERT_FILE)
               (where path (file-exists? path)) path)
             (accumulate [found nil _ path (ipairs ca-candidates) &until found]
               (when (file-exists? path) path))
             (error "https: no CA certificate bundle found; set SSL_CERT_FILE"))))
  cafile)

;;; Hostname verification

(fn host-matches? [pattern host]
  "Does certificate name `pattern` cover `host`? Supports a single leftmost
  wildcard label (`*.example.com` matches `a.example.com`, not
  `a.b.example.com` or `example.com`)."
  (let [pattern (pattern:lower)
        host (host:lower)]
    (if (= pattern host) true
        (pattern:match "^%*%.")
        (let [suffix (pattern:sub 2)        ; ".example.com"
              label-len (- (length host) (length suffix))]
          (and (suffix:find "%." 2)          ; refuse "*.com"
               (> label-len 0)
               (= (host:sub (+ label-len 1)) suffix)
               (not (: (host:sub 1 label-len) :find "%."))))
        false)))

(fn cert-names [cert]
  "DNS names from the subjectAltName extension; the subject's commonName
  only if there are none (per RFC 6125)."
  (let [san (?. (cert:extensions) "2.5.29.17" :dNSName)]
    (if (and san (< 0 (length san)))
        san
        (icollect [_ entry (ipairs (cert:subject))]
          (when (= entry.name :commonName) entry.value)))))

(fn check-host [sock host]
  (let [cert (sock:getpeercertificate)
        names (if cert (cert-names cert) [])]
    (when (not (accumulate [ok false _ name (ipairs names) &until ok]
                 (host-matches? name host)))
      (socket.try nil (.. "certificate is not valid for " host
                          " (valid for: " (table.concat names ", ") ")")))))

;;; Connection object for socket.http's `create` hook

(fn make-create [params]
  "Return a `create` function for socket.http that opens a TCP connection,
  upgrades it to TLS and verifies the peer before any HTTP is sent."
  (fn []
    (let [conn {:sock (socket.try (socket.tcp))}]
      ;; socket.http calls socket methods on conn; forward them to the
      ;; current underlying socket (plain TCP, then TLS after connect).
      (setmetatable conn {:__index (fn [_ method]
                                     (fn [self ...]
                                       (let [sock self.sock]
                                         ((. sock method) sock ...))))})
      (fn conn.settimeout [self]
        (self.sock:settimeout M.timeout))
      (fn conn.connect [self host port]
        (socket.try (self.sock:connect host port))
        (set self.sock (socket.try (ssl.wrap self.sock params)))
        (self.sock:sni host)
        (self.sock:settimeout M.timeout)
        ;; dohandshake returns true, or false/nil plus an error message
        (let [(ok err) (self.sock:dohandshake)]
          (when (not ok)
            (self.sock:close)
            (socket.try nil (.. "TLS handshake with " host " failed: "
                                (tostring err)))))
        (check-host self.sock host)
        1)
      conn)))

;;; Public API

(fn M.request [method url ?opts]
  "Make an HTTPS request. `opts` may contain:
    :headers  table of request headers
    :body     request body string
  Returns {:status :headers :body}. Redirects are not followed."
  (when (not (url:match "^[hH][tT][tT][pP][sS]://"))
    (error (.. "https: refusing non-https URL: " url) 2))
  (let [opts (or ?opts {})
        headers (collect [k v (pairs (or opts.headers {}))]
                  (k:lower) v)
        chunks []
        params {:mode :client
                :protocol :any
                :options [:all :no_sslv2 :no_sslv3 :no_tlsv1 :no_tlsv1_1]
                :verify [:peer :fail_if_no_peer_cert]
                :cafile (find-cafile)}]
    (when opts.body
      (set headers.content-length (tostring (length opts.body))))
    (let [url (if (url:match "^[^/]*//[^/]*:%d") url
                  ;; socket.http defaults to port 80; make 443 explicit
                  (url:gsub "^([^/]*//[^/?#]*)" "%1:443" 1))
          (ok status resp-headers)
          (http.request {: url
                         : method
                         : headers
                         :source (when opts.body
                                   (ltn12.source.string opts.body))
                         :sink (ltn12.sink.table chunks)
                         :redirect false
                         :create (make-create params)})]
      (when (not ok)
        (error (.. "https: " method " " url ": " (tostring status)) 2))
      {: status :headers resp-headers :body (table.concat chunks)})))

(fn M.request-json [method url ?opts]
  "Like `request`, but `opts.json` (if given) is encoded as the request body,
  and a JSON response body is decoded into `:data`."
  (let [opts (or ?opts {})
        headers (collect [k v (pairs (or opts.headers {}))
                          &into {:accept "application/json"}]
                  (k:lower) v)]
    (when (not= nil opts.json)
      (set headers.content-type "application/json")
      (set opts.body (json.encode opts.json)))
    (let [res (M.request method url {: headers :body opts.body})]
      (when (and (res.body:match "%S")
                 (: (or (?. res.headers :content-type) "") :find
                    "application/json" 1 true))
        (set res.data (json.decode res.body)))
      res)))

;; exposed for tests
(set M._host-matches? host-matches?)

M
