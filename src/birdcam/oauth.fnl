;;; Google OAuth for a headless device.
;;;
;;; `authorize` runs the device flow once (you approve on a phone/laptop) and
;;; stores the refresh token in <state-dir>/token.json. `access-token` then
;;; mints short-lived access tokens from it as needed.

(local socket (require :socket))
(local json (require :io.gitlab.andreyorst.json))
(local https (require :birdcam.https))
(local utils (require :birdcam.utils))

(local scope "https://www.googleapis.com/auth/youtube")
(local device-code-uri "https://oauth2.googleapis.com/device/code")

(fn client [conf]
  (let [secret (utils.read-json conf.client-secret-file)]
    (or secret.installed secret.web
        (error (.. "unrecognised client secret file: " conf.client-secret-file)))))

(fn token-path [conf] (.. conf.state-dir "/token.json"))

(fn post-form [uri params]
  (https.request-json :POST uri
                      {:headers {:content-type "application/x-www-form-urlencoded"}
                       :body (utils.form-encode params)}))

(fn authorize [conf]
  "Interactive device flow; saves the refresh token."
  (let [{: client-id : client-secret : token-uri} (client conf)
        res (post-form device-code-uri {:client_id client-id : scope})
        d (or res.data {})]
    (when (not= res.status 200)
      (error (.. "device code request failed (" res.status "): " res.body
                 "\nThe OAuth client must be of type \"TVs and Limited Input devices\".")
             0))
    (print (.. "\nOn any device, open  " d.verification_url
               "\nand enter the code   " d.user_code "\n"))
    (print "Waiting for approval...")
    (var interval (or d.interval 5))
    (var token nil)
    (let [deadline (+ (os.time) (or d.expires_in 1800))]
      (while (not token)
        (when (> (os.time) deadline)
          (error "timed out waiting for approval" 0))
        (socket.sleep interval)
        (let [r (post-form token-uri {:client_id client-id
                                      :client_secret client-secret
                                      :device_code d.device_code
                                      :grant_type "urn:ietf:params:oauth:grant-type:device_code"})]
          (case (?. r.data :error)
            nil (if (and (= r.status 200) (?. r.data :refresh_token))
                    (set token r.data)
                    (error (.. "unexpected token response (" r.status "): " r.body) 0))
            :authorization_pending nil
            :slow_down (set interval (+ interval 5))
            err (error (.. "authorization failed: " err " "
                           (or (?. r.data :error_description) "")) 0)))))
    (os.execute (.. "mkdir -p " (utils.shell-quote conf.state-dir)))
    (utils.write-private (token-path conf)
                         (json.encode {:refresh_token token.refresh_token}))
    (print (.. "Authorized. Refresh token saved to " (token-path conf)))))

(var cached nil) ; {:token "..." :expires <epoch>}

(fn access-token [conf]
  "A valid access token, refreshed when close to expiry."
  (when (or (not cached) (< (- cached.expires (os.time)) 120))
    (let [path (token-path conf)
          _ (when (not (utils.file-exists? path))
              (error (.. "no token at " path "; run `birdcam auth` first") 0))
          {: refresh-token} (utils.read-json path)
          {: client-id : client-secret : token-uri} (client conf)
          r (post-form token-uri {:client_id client-id
                                  :client_secret client-secret
                                  :refresh_token refresh-token
                                  :grant_type :refresh_token})]
      (when (not= r.status 200)
        (error (.. "token refresh failed (" r.status "): " r.body
                   (if (= (?. r.data :error) :invalid_grant)
                       "\nThe refresh token was revoked or expired; run `birdcam auth` again."
                       ""))
               0))
      (set cached {:token r.data.access_token
                   :expires (+ (os.time) (or r.data.expires_in 3600))})))
  cached.token)

(fn invalidate [] (set cached nil))

{: authorize : access-token : invalidate}
