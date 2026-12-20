import os
import requests
from pathlib import Path
import json

BASE_DIR = Path(__file__).resolve().parent.parent

API_URL = os.getenv("API_URL", "http://127.0.0.1:5000/api/reviews")

page = 1
limit = 5000
all_reviews = []

print("Starting REST API extraction...")

while True:
    response = requests.get(
        API_URL,
        params={"page": page, "limit": limit},
        timeout=30
    )

    response.raise_for_status()
    result = response.json()

    records = result["data"]

    if not records:
        break

    all_reviews.extend(records)

    print(f"Page {page}: {len(records)} records extracted")

    if len(all_reviews) >= result["total_records"]:
        break

    page += 1

if len(all_reviews) != result["total_records"]:
    raise ValueError("API record count mismatch")

output_file = BASE_DIR / "data" / "raw" / "api_reviews.json"

with open(output_file, "w", encoding="utf-8") as file:
    json.dump(all_reviews, file, ensure_ascii=False)

print("\n===== REST API EXTRACTION SUMMARY =====")
print("Total reviews extracted:", len(all_reviews))
print("Pages processed:", page)
print("Extraction status: SUCCESS")