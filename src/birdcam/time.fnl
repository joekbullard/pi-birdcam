;;; UTC timestamps without depending on the local timezone (os.time
;;; interprets a date table as local time, so it can't parse UTC).

(fn days-from-civil [y m d]
  "Days since 1970-01-01 for a proleptic Gregorian date (H. Hinnant)."
  (let [y (if (<= m 2) (- y 1) y)
        era (// y 400)
        yoe (- y (* era 400))
        doy (+ (// (+ (* 153 (if (> m 2) (- m 3) (+ m 9))) 2) 5) (- d 1))
        doe (+ (* yoe 365) (// yoe 4) (- (// yoe 100)) doy)]
    (+ (* era 146097) doe -719468)))

(fn parse [s]
  "RFC 3339 timestamp -> seconds since the epoch, or nil."
  (when (= (type s) :string)
    (case (s:match "^(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)(.*)$")
      (y mo d h mi sec rest)
      (let [offset (case (rest:match "([+-])(%d%d):?(%d%d)$")
                     (sign oh om) (* (if (= sign "-") -1 1)
                                     (+ (* (tonumber oh) 3600) (* (tonumber om) 60)))
                     _ 0)]
        (- (+ (* 86400 (days-from-civil (tonumber y) (tonumber mo) (tonumber d)))
              (* 3600 (tonumber h)) (* 60 (tonumber mi)) (tonumber sec))
           offset)))))

(fn format [t]
  "Seconds since the epoch -> RFC 3339 UTC string."
  (os.date "!%Y-%m-%dT%H:%M:%SZ" t))

{: parse : format}
