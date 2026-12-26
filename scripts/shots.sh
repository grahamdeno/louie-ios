#!/bin/bash
# Takes pictures of the app in a simulator, with made-up and public domain songs. Usage: shots.sh <simulator id> <Louie.app> <folder>
set -u
UDID=$1; APP=$2; OUT=$3; ID=com.grahamdeno.louie
mkdir -p "$OUT"
xcrun simctl bootstatus "$UDID" -b
xcrun simctl status_bar "$UDID" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
xcrun simctl install "$UDID" "$APP"
shot() { # look, text size, file, wait, "K=V K=V", flags
  xcrun simctl ui "$UDID" appearance "$1"
  xcrun simctl ui "$UDID" content_size "$2"
  xcrun simctl terminate "$UDID" $ID 2>/dev/null
  local e=(); for kv in $5; do e+=("SIMCTL_CHILD_$kv"); done
  env ${e[@]+"${e[@]}"} xcrun simctl launch "$UDID" $ID -fresh $6 >/dev/null
  sleep "$4"
  xcrun simctl io "$UDID" screenshot "$OUT/$3.png" >/dev/null 2>&1
}
shot dark large warmup 8 "" "-demo"; rm -f "$OUT/warmup.png"
for look in dark light; do
  shot $look large songbook-$look 4 "" "-demo"
  shot $look large song-$look 4 "LOUIE_SONG=susanna" "-demo"
  shot $look large playing-$look 9 "LOUIE_SONG=susanna" "-demo -play"
  shot $look large tools-$look 4 "LOUIE_SONG=susanna" "-demo -tools"
  shot $look large finished-$look 5 "LOUIE_SONG=susanna" "-demo -finished"
  shot $look large move-$look 4 "LOUIE_SONG=lantern" "-demo -move"
  shot $look large tuner-$look 5 "LOUIE_CENTS=-14" "-demo -tuner -fakeGuitar"
  shot $look large rehearse-$look 4 "LOUIE_TAB=rehearse" "-demo"
  shot $look large me-$look 4 "LOUIE_TAB=me" "-demo -testTools"
done
for look in dark light; do
  shot $look large get-review-$look 7 "LOUIE_GET=down_in_the_valley LOUIE_KEY=sk-ant-made-up-key-for-tests" "-demo -fakeLookup"
  shot $look large get-key-$look 4 "LOUIE_GET=down_in_the_valley" "-demo -fakeLookup"
done
for look in dark light; do
  shot $look large verses-$look 4 "LOUIE_SONG=boats" "-demo -verses -move"
  shot $look large fill-$look 5 "LOUIE_SONG=boats" "-demo -verses -move -fill"
  shot $look large check-$look 6 "LOUIE_SONG=boats" "-demo -verses -move -check"
  shot $look large ask-$look 5 "LOUIE_SONG=boats" "-demo -verses -move -ask"
done
for f in fill check ask; do shot light accessibility-extra-large $f-bigtext 6 "LOUIE_SONG=boats" "-demo -verses -move -$f"; done
shot light accessibility-extra-large verses-bigtext 5 "LOUIE_SONG=boats" "-demo -verses -move"
M="-demo -verses -fakeMusic"
for look in dark light; do
  shot $look large pick-$look 5 "LOUIE_SONG=boats" "$M -recording"
  shot $look large with-$look 5 "LOUIE_SONG=boats" "$M -linked"
  shot $look large along-$look 17 "LOUIE_SONG=boats" "$M -linked -play"
  shot $look large nomusic-$look 5 "LOUIE_SONG=boats LOUIE_MUSIC=offline" "$M -linked -play"
done
shot dark large recording-dark 5 "LOUIE_SONG=boats" "$M -linked -recording"
shot dark large unlinked-dark 4 "LOUIE_SONG=boats" "$M"
shot light accessibility-extra-large pick-bigtext 5 "LOUIE_SONG=boats" "$M -recording"
shot light accessibility-extra-large with-bigtext 5 "LOUIE_SONG=boats" "$M -linked"
shot light accessibility-extra-large recording-bigtext 5 "LOUIE_SONG=boats" "$M -linked -recording"
shot light accessibility-extra-large nomusic-bigtext 6 "LOUIE_SONG=boats LOUIE_MUSIC=nosubscription" "$M -linked -play"
shot dark large get-working-dark 4 "LOUIE_GET=down_in_the_valley LOUIE_LOOKUP=slow LOUIE_KEY=sk-ant-made-up-key-for-tests" "-demo -fakeLookup"
shot dark large get-words-only-dark 6 "LOUIE_GET=down_in_the_valley LOUIE_LOOKUP=nochords LOUIE_KEY=sk-ant-made-up-key-for-tests" "-demo -fakeLookup"
shot dark large get-offline-dark 6 "LOUIE_GET=down_in_the_valley LOUIE_LOOKUP=offline LOUIE_KEY=sk-ant-made-up-key-for-tests" "-demo -fakeLookup"
shot light accessibility-extra-large get-review-bigtext 8 "LOUIE_GET=down_in_the_valley LOUIE_KEY=sk-ant-made-up-key-for-tests" "-demo -fakeLookup"
shot light accessibility-extra-large get-key-bigtext 5 "LOUIE_GET=down_in_the_valley" "-demo -fakeLookup"
shot dark large empty-dark 4 "" ""
shot dark large practice-dark 4 "LOUIE_SONG=lantern" "-demo -practice"
shot dark large tab-dark 4 "LOUIE_SONG=tab" "-demo"
shot dark large tuned-dark 20 "LOUIE_CENTS=0" "-demo -tuner -fakeGuitar"
shot dark large playing-lantern-dark 11 "LOUIE_SONG=lantern" "-demo -play"
shot light large playing-lantern-light 9 "LOUIE_SONG=lantern" "-demo -play"
for s in songbook:: song:LOUIE_SONG=susanna: playing:LOUIE_SONG=susanna:-play rehearse:LOUIE_TAB=rehearse: me:LOUIE_TAB=me: tuner:LOUIE_CENTS=-14:"-tuner -fakeGuitar" tools:LOUIE_SONG=susanna:-tools finished:LOUIE_SONG=susanna:-finished move:LOUIE_SONG=susanna:-move; do
  IFS=: read -r n e f <<< "$s"
  shot light accessibility-extra-large "$n-bigtext" 5 "$e" "-demo $f"
done
xcrun simctl ui "$UDID" content_size large
ls "$OUT" | wc -l
