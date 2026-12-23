"""Check the property descriptions Xcode exposes to Siri in a built iOS or Catalyst app."""

import json
from pathlib import Path
import subprocess
import sys


EXPECTED = {
    "AvalancheForecastEntity": {
        "region", "forecastDate", "dangerLevel", "summary", "validUntil",
        "downloadedAt", "isCached", "emergencyWarning", "source",
    },
    "RegionConfigOptionAppEntity": {"regionId"},
}


def analyze(app, language):
    return json.loads(subprocess.check_output([
        "xcrun", "sirimetadataanalyzer", str(app), "--skip-embedded-apps",
        "--format", "json", "--language", language,
    ]))


def descriptions(report):
    return {
        (entity["identifier"], prop["name"]): (prop.get("description") or "").strip()
        for entity in report["toolbox"]["entities"] for prop in entity["properties"]
    }


def check(app):
    english = analyze(app, "en")
    originals = descriptions(english)
    languages = ["en", *(lang for lang in english["localization"]["availableLanguages"] if lang != "en")]
    errors = []
    for language in languages:
        properties = originals if language == "en" else descriptions(analyze(app, language))
        for entity, names in EXPECTED.items():
            for name in sorted(names):
                description = properties.get((entity, name))
                if not description:
                    errors.append(f"{language} {entity}.{name} is missing its description")
                elif language != "en" and description == originals.get((entity, name)):
                    errors.append(f"{language} {entity}.{name} uses the English description")
        if errors:
            sys.exit("\n".join(errors))
    print(f"Verified Siri property descriptions in {', '.join(languages)}")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("Usage: python3 scripts/check_siri_properties.py /path/to/Skredvarsel.app")
    check(Path(sys.argv[1]))
