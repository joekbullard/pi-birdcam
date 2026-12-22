{:deps {;; JSON encode/decode for YouTube Data API request/response bodies.
        ;; Pulls in reader.fnl via its own deps.fnl.
        :io.gitlab.andreyorst/json.fnl
        {:type :git :sha "918a56143038d7652af95098eb1e2d9d035b38a5"}

        ;; TLS for luasocket; used by src/birdcam/https.fnl for the YouTube
        ;; API and OAuth token endpoint. deps wants rock dependencies listed
        ;; explicitly, hence luasocket here.
        :luasec
        {:type :rock :version "1.3.2-1"
         :dependencies {:luasocket {:type :rock :version "3.1.0-1"}}}}

 :paths {:fennel ["src/?.fnl" "src/?/init.fnl"]}}
