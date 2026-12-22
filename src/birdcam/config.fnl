;;; Configuration: a JSON file ($BIRDCAM_CONFIG, default
;;; /etc/birdcam/config.json) merged over these defaults. Keys may be written
;;; snake_case or kebab-case in the file.

(local {: read-json : file-exists?} (require :birdcam.utils))

(local defaults
  {;; OAuth client downloaded from Google Cloud console
   ;; (type "TVs and Limited Input devices")
   :client-secret-file "/etc/birdcam/client-secret.json"
   ;; refresh token and RTMP URL are written here
   :state-dir "/var/lib/birdcam"
   ;; broadcast title; os.date format, local time of the broadcast start
   :title "Bird box live %d %b %Y %H:%M"
   :description "Live from the bird box."
   ;; public | unlisted | private
   :privacy "unlisted"
   ;; YouTube only archives streams up to 12 hours, so stay just under
   :chunk-hours 11.9
   ;; title of the reusable YouTube stream (stream key) this camera uses
   :stream-title "birdcam"
   ;; how often to check on the live broadcast
   :poll-seconds 60})

(fn load [?path]
  (let [path (or ?path (os.getenv :BIRDCAM_CONFIG) "/etc/birdcam/config.json")
        user (if (file-exists? path) (read-json path) {})
        conf (collect [k v (pairs user)
                       &into (collect [k v (pairs defaults)] k v)]
               k v)]
    (set conf.path path)
    conf))

{: load : defaults}
