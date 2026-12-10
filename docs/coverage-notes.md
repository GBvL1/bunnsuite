# Data source coverage (probed 2026-12-10)
Source of the table in `Sources/Suite/Coverage.swift`. Re-probe before changing it.
- Open-Meteo ECMWF/GFS/ICON, MET Norway locationforecast, Open-Meteo air quality: global.
- SMHI snow1g: 200 for Nordics, Baltics, Poland, Berlin/Hamburg, Amsterdam, London and Aberdeen, St Petersburg, Murmansk. 404 for Reykjavik, Edinburgh, Paris. Irregular edge, roughly north of 51.5°N.
- MET nowcast radar: ok in Norway, Sweden, Finland, Copenhagen. No coverage in Aarhus, Hamburg, Baltics, Gdansk (200 "no coverage"); 422 outside the area (Berlin, London, Amsterdam, Warsaw, New York).
- Warnings: SMHI (Sweden), MET MetAlerts (Norway); the app gates to lat 54–72, lon 3–32.
- Marine: coastal places only (Stockholm, New York, Tokyo, Sydney yes; Berlin, Madrid, Nairobi, Zürich no; Oslo inner fjord no).
- SL: Stockholm county (6,507 sites, lat 58.74–60.34, lon 17.28–19.17).
- Entur: Norway-wide (geocoder probed: Bergen, Stavanger, Kirkenes); journey-planner not probed by the research pass.
- transport.opendata.ch: Switzerland plus border towns (Konstanz, Lindau, Bregenz, Como, Chiasso, Strasbourg, Mulhouse).
- Transitous: stops in DE, SE, NO, DK, FI, GB, FR, NL, IT, ES, PL, US, JP, AT, CH, AU, CA; depends on community feeds.
- Not verified: Open-Meteo minutely_15 fallback reach; Open-Meteo usage terms.
