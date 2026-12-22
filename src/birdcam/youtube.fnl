;;; Thin wrappers over the YouTube Data API v3 live streaming endpoints.
;;; Every function raises on a non-2xx response; the message contains the
;;; API's error reason (e.g. "redundantTransition").
;;;
;;; Quota (default 10,000 units/day): list calls cost 1, insert/bind/
;;; transition ~50. Polling once a minute plus two rollovers a day uses
;;; well under 2,000.

(local https (require :birdcam.https))
(local oauth (require :birdcam.oauth))
(local {: form-encode} (require :birdcam.utils))

(local api "https://www.googleapis.com/youtube/v3/")

(fn call [conf method path params ?body]
  (let [url (.. api path "?" (form-encode params))
        attempt #(https.request-json
                  method url
                  {:headers {:authorization (.. "Bearer " (oauth.access-token conf))}
                   :json ?body
                   ;; Google rejects a POST without Content-Length
                   :body (when (and (= nil ?body) (not= method :GET)) "")})
        res (case (attempt)
              {:status 401} (do (oauth.invalidate) (attempt))
              r r)]
    (if (and (<= 200 res.status) (< res.status 300))
        (or res.data {})
        (error (string.format "YouTube %s %s: %s %s: %s" method path res.status
                              (or (?. res.data :error :errors 1 :reason) "")
                              (or (?. res.data :error :message) res.body))
               0))))

;;; Streams (the ingest endpoint / stream key the encoder pushes to)

(fn find-stream [conf]
  (let [res (call conf :GET :liveStreams
                  {:part "id,snippet,cdn,status" :mine "true" :maxResults 50})]
    (accumulate [found nil _ s (ipairs (or res.items [])) &until found]
      (when (= (?. s :snippet :title) conf.stream-title) s))))

(fn create-stream [conf]
  (call conf :POST :liveStreams {:part "id,snippet,cdn,contentDetails,status"}
        {:snippet {:title conf.stream-title
                   :description "Bird box camera (managed by birdcam)"}
         :cdn {:ingestionType :rtmp :resolution :variable :frameRate :variable}
         :contentDetails {:isReusable true}}))

(fn ensure-stream [conf]
  "The reusable stream named conf.stream-title, created if missing."
  (or (find-stream conf) (create-stream conf)))

(fn ingest-url [stream]
  (let [info stream.cdn.ingestionInfo]
    (.. (or info.rtmpsIngestionAddress info.ingestionAddress) "/" info.streamName)))

(fn stream-status [conf stream-id]
  "created | ready | active | inactive | error"
  (let [res (call conf :GET :liveStreams {:part "status" :id stream-id})]
    (?. res :items 1 :status :streamStatus)))

;;; Broadcasts (the individual YouTube videos)

(fn list-broadcasts [conf status]
  "status: active | upcoming | completed | all"
  (let [res (call conf :GET :liveBroadcasts
                  {:part "id,snippet,contentDetails,status"
                   :broadcastStatus status :broadcastType :all :maxResults 50})]
    (or res.items [])))

(fn insert-broadcast [conf {: title : description : start}]
  (call conf :POST :liveBroadcasts {:part "id,snippet,contentDetails,status"}
        {:snippet {: title : description :scheduledStartTime start}
         :status {:privacyStatus conf.privacy :selfDeclaredMadeForKids false}
         :contentDetails {;; we start/stop explicitly, so an encoder hiccup
                          ;; doesn't end the broadcast early
                          :enableAutoStart false
                          :enableAutoStop false
                          :enableDvr true
                          ;; enableEmbed is left to the channel default:
                          ;; channels that can't embed live streams get
                          ;; 400 invalidEmbedSetting if it's set to true
                          :recordFromStart true
                          :latencyPreference :normal
                          ;; no "testing" stage: ready -> live directly
                          :monitorStream {:enableMonitorStream false}}}))

(fn bind [conf broadcast-id stream-id]
  (call conf :POST "liveBroadcasts/bind"
        {:id broadcast-id :streamId stream-id :part "id,contentDetails"}))

(fn transition [conf broadcast-id status]
  "status: testing | live | complete"
  (call conf :POST "liveBroadcasts/transition"
        {:id broadcast-id :broadcastStatus status :part "id,status"}))

{: call : ensure-stream : ingest-url : stream-status
 : list-broadcasts : insert-broadcast : bind : transition}
