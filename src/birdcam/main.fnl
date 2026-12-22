;;; Entry point.  birdcam auth | run | status

(local config (require :birdcam.config))
(local oauth (require :birdcam.oauth))
(local scheduler (require :birdcam.scheduler))

(local usage "usage: birdcam <command>

  auth    authorize this device with your YouTube account (one time)
  run     keep a live broadcast going, rolling over every chunk_hours
  status  show the stream and its live/upcoming broadcasts

Config: $BIRDCAM_CONFIG or /etc/birdcam/config.json")

(fn main [cmd]
  (let [conf (config.load)]
    (case cmd
      :auth (oauth.authorize conf)
      :run (scheduler.run conf)
      :status (scheduler.status conf)
      _ (do (io.stderr:write usage "\n") (os.exit 2)))))

(case (pcall main (. arg 1))
  (false err) (do (io.stderr:write "birdcam: " (tostring err) "\n") (os.exit 1)))
