import os
from flask import Flask, jsonify, request
from pathlib import Path
import json

app = Flask(__name__)

BASE_DIR = Path(__file__).resolve().parent.parent
FILE_PATH = BASE_DIR / "data" / "raw" / "reviews.json"

# Load customer review records
with open(FILE_PATH, "r", encoding="utf-8") as file:
    reviews = json.load(file)

# API health check
@app.route("/health")
def health():
    return jsonify({
        "status": "running",
        "total_reviews": len(reviews)
    })

# Customer review API
@app.route("/api/reviews")
def get_reviews():
    page = request.args.get("page", 1, type=int)
    limit = request.args.get("limit", 1000, type=int)

    if page < 1 or limit < 1 or limit > 5000:
        return jsonify({"error": "Invalid pagination"}), 400

    start = (page - 1) * limit
    end = start + limit

    return jsonify({
        "page": page,
        "total_records": len(reviews),
        "records_returned": len(reviews[start:end]),
        "data": reviews[start:end]
    })

if __name__ == "__main__":
      app.run(host=os.getenv("API_HOST", "127.0.0.1"), port=5000, debug=False)