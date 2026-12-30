#!/usr/bin/env python3
"""Prepare a folder of recorded forecasts for screenshots of a past day.

The Swedish overview, which the region list and the map use, has no date parameter: it
always has the levels of right now. This script saves it with the levels that were
published for the chosen day, read from that day's bulletins. Nothing is invented: an
area without a bulletin that day becomes "not assessed".

A Debug build with the folder in its app-group container answers from it, and saves
every other response there the first time it is asked for (see ForecastRecording.swift).

Usage: scripts/record_forecasts.py 2026-03-19
Writes build/forecast-recordings/2026-03-19/
"""
import json
import re
import sys
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from datetime import date
from pathlib import Path

BASE = "https://www.lavinprognoser.se"
# The app asks for these two, in Swedish and in English.
OVERVIEWS = {"sv": f"{BASE}/.json", "en": f"{BASE}/en.json"}
NOT_ASSESSED = {"sv": "Ej bedömd", "en": "Not assessed"}
ROOT = Path(__file__).resolve().parent.parent


def file_name(url):
    """The same name as ForecastRecording.fileName(for:) in the app."""
    return re.sub(r"[^A-Za-z0-9]+", "_", url.split("://", 1)[1]).strip("_") + ".json"


def download(url):
    """The JSON at an address, or None when the page doesn't exist."""
    request = urllib.request.Request(url, headers={"User-Agent": "Skredvarsel screenshots"})
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            return json.load(response)
    except urllib.error.HTTPError as error:
        if error.code == 404:
            return None
        raise


def page(link, day):
    path = link["url"].split("?")[0].rstrip("/")
    data = download(f"{BASE}{path}/index.json?forecast_date={day}")
    return data["content"] if data else {}


def with_level(link, forecast, language):
    """The area's link with the level of the day's bulletin."""
    risk = forecast["risk"] if forecast else 0
    text = forecast["riskLabel"] if forecast else NOT_ASSESSED[language]
    return {**link, "risk": risk, "riskText": text, "areaSubPageLinks": None}


def on_day(link, day, language):
    content = page(link, day)
    parts = content.get("subForecastPageLinks") or []
    dated = with_level(link, content.get("forecast"), language)
    if parts and not content.get("forecast"):
        dated["areaSubPageLinks"] = [with_level(part, page(part, day).get("forecast"), language) for part in parts]
    return dated


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    day = date.fromisoformat(sys.argv[1]).isoformat()
    folder = ROOT / "build" / "forecast-recordings" / day
    folder.mkdir(parents=True, exist_ok=True)

    for language, url in OVERVIEWS.items():
        overview = download(url)
        area = overview["content"]["areaPageLinksArea"]
        links = area["areaPageLinks"]
        with ThreadPoolExecutor(4) as pool:
            area["areaPageLinks"] = list(
                pool.map(lambda link: on_day(link, day, language) if link["areaId"] > 0 else link, links))
        (folder / file_name(url)).write_text(json.dumps(overview, ensure_ascii=False))
        print(f"{language}: {folder / file_name(url)}")
        for link in area["areaPageLinks"]:
            parts = [(part["areaName"], part["risk"]) for part in link["areaSubPageLinks"] or []]
            print(f"  {link['risk']}  {link['riskText'] or ''}  {link['areaName']}  {parts or ''}")


if __name__ == "__main__":
    main()
