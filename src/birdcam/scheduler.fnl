;;; The long-running loop: keep exactly one live broadcast bound to the
;;; camera's stream, and roll it over to a fresh broadcast before it reaches
;;; YouTube's 12 hour archive limit.
;;;
;;; The encoder (rpicam-vid | ffmpeg, a separate service) pushes continuously
;;; to one reusable stream key. Rolling over is: transition the old broadcast
;;; to "complete", insert a new one, bind it to the same stream, transition it
;;; to "live". The video gap is a few seconds.
;;;
;;; All state lives on YouTube, so restarting this process (or the Pi) picks
;;; up the broadcast already in progress.

(local socket (require :socket))
(local yt (require :birdcam.youtube))
(local time (require :birdcam.time))
(local utils (require :birdcam.utils))

(fn log [fmt ...]
  (io.stderr:write (string.format (.. fmt "\n") ...))
  (io.stderr:flush))

(fn started-at [b now]
  ;; actualStartTime is missing for a moment while "liveStarting"
  (or (time.parse (?. b :snippet :actualStartTime)) now))

(fn plan [live now chunk-secs]
  "Pure decision for one tick. `live` is our active broadcasts.
  Returns {:expire [broadcasts to complete] :current <broadcast or nil>
           :remaining <secs left on current>}."
  (let [expire [] keep []]
    (each [_ b (ipairs live)]
      (table.insert (if (>= (- now (started-at b now)) chunk-secs) expire keep) b))
    ;; more than one still young shouldn't happen; keep the newest
    (table.sort keep #(> (started-at $1 now) (started-at $2 now)))
    (for [i 2 (length keep)] (table.insert expire (. keep i)))
    (let [current (. keep 1)]
      {: expire : current
       :remaining (when current
                    (- chunk-secs (- now (started-at current now))))})))

(fn bound-to [broadcasts stream-id]
  (icollect [_ b (ipairs broadcasts)]
    (when (= (?. b :contentDetails :boundStreamId) stream-id) b)))

(fn go-live [conf stream]
  "Start a broadcast on `stream`. Returns seconds to sleep."
  (let [status (yt.stream-status conf stream.id)]
    (if (not= status :active)
        (do (log "waiting for encoder (stream status: %s)" (tostring status)) 15)
        ;; reuse a broadcast left 'upcoming' by an earlier failed attempt
        (let [b (or (. (bound-to (yt.list-broadcasts conf :upcoming) stream.id) 1)
                    (let [now (os.time)
                          b (yt.insert-broadcast
                             conf {:title (os.date conf.title now)
                                   :description conf.description
                                   :start (time.format now)})]
                      (log "created broadcast %s %q" b.id b.snippet.title)
                      (yt.bind conf b.id stream.id)
                      b))]
          (yt.transition conf b.id :live)
          (log "broadcast %s is live: https://youtu.be/%s" b.id b.id)
          10))))

(fn tick [conf stream]
  "One pass of the loop. Returns seconds to sleep."
  (let [now (os.time)
        chunk (* conf.chunk-hours 3600)
        live (bound-to (yt.list-broadcasts conf :active) stream.id)
        {: expire : current : remaining} (plan live now chunk)]
    (each [_ b (ipairs expire)]
      (log "completing broadcast %s (started %s)" b.id
           (tostring (?. b :snippet :actualStartTime)))
      (yt.transition conf b.id :complete))
    (if current
        (math.max 1 (math.min conf.poll-seconds remaining))
        (go-live conf stream))))

(fn setup-stream [conf]
  (let [stream (yt.ensure-stream conf)
        path (.. conf.state-dir "/rtmp-url")]
    (utils.write-private path (yt.ingest-url stream))
    (log "using stream %s %q; ingest URL written to %s"
         stream.id stream.snippet.title path)
    stream))

(fn run [conf]
  (log "birdcam scheduler starting (chunks of %s h, privacy %s)"
       (tostring conf.chunk-hours) conf.privacy)
  (var stream nil)
  (while true
    (let [(ok wait) (xpcall #(do (when (not stream) (set stream (setup-stream conf)))
                                 (tick conf stream))
                            #(if (and (= (type $) :string) (not ($:find "traceback")))
                                 (debug.traceback $ 2)
                                 $))]
      (when (not ok) (log "error: %s" (tostring wait)))
      (socket.sleep (if ok wait 60)))))

(fn status [conf]
  (let [stream (yt.ensure-stream conf)]
    (print (string.format "stream %s %q: %s" stream.id stream.snippet.title
                          (tostring (yt.stream-status conf stream.id))))
    (each [_ kind (ipairs [:active :upcoming])]
      (each [_ b (ipairs (bound-to (yt.list-broadcasts conf kind) stream.id))]
        (print (string.format "%-8s %s %-12s %s  https://youtu.be/%s" kind
                              (or b.snippet.actualStartTime b.snippet.scheduledStartTime "")
                              b.status.lifeCycleStatus b.snippet.title b.id))))))

{: run : status : plan}
