(local json (require :io.gitlab.andreyorst.json))

(fn snake->kebab [s]
  "returns `s` as kebab-case"
  (pick-values 1 (string.gsub (s:lower) "_" "-")))

(fn map-keys [f x]
  "copy of `m` with fn `f` applied to every string key"
  (if (= (type x) :table)
      (collect [k v (pairs x)]
        (values (if (= (type k) :string) (f k) k)
                (map-keys f v)))
      x))

(fn file-exists? [path]
  (case (io.open path)
    f (do (f:close) true)
    _ false))

(fn read-json [path]
  "Read a json file, returning map with kebab-case keys"
  (with-open [f (assert (io.open path :r))]
    (map-keys snake->kebab (json.decode (f:read :a)))))

(fn shell-quote [s]
  (.. "'" (pick-values 1 (s:gsub "'" "'\\''")) "'"))

(fn write-private [path content]
  "Atomically write `content` to `path`, readable by the owner only."
  (let [tmp (.. path ".tmp")]
    ;; create empty and restrict permissions before any secret is written
    (with-open [f (assert (io.open tmp :w))] nil)
    (os.execute (.. "chmod 600 " (shell-quote tmp)))
    (with-open [f (assert (io.open tmp :w))]
      (f:write content))
    (assert (os.rename tmp path))))

(fn url-encode [s]
  (pick-values 1 (string.gsub (tostring s) "[^%w%-%._~]"
                              #(string.format "%%%02X" (string.byte $)))))

(fn form-encode [t]
  "application/x-www-form-urlencoded (also used for query strings)"
  (table.concat (icollect [k v (pairs t)]
                  (.. (url-encode k) "=" (url-encode v)))
                "&"))

{: read-json : map-keys : snake->kebab : file-exists? : write-private
 : url-encode : form-encode : shell-quote}
