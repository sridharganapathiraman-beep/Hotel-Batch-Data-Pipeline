import pandas as pd
import numpy as np
from faker import Faker
import random
import os
from datetime import date
fake = Faker("en_IN")

random.seed(42)
np.random.seed(42)
Faker.seed(42)

os.makedirs("data/raw", exist_ok=True)

# Generate 14 fictional hotel properties
properties = []

for i in range(1, 15):
    properties.append({
        "property_id": f"HTL{i:03d}",
        "property_name": f"Hotel {fake.last_name()} Palace",
        "city": "Guwahati",
        "state": "Assam",
        "total_rooms": random.randint(50, 250),
        "star_rating": random.randint(2, 5)
    })

properties_df = pd.DataFrame(properties)

properties_df.to_csv("data/raw/properties.csv", index=False)

print(properties_df)
print("Total properties generated:", len(properties_df))
# Generate 50,000 guest records
guests = []

for i in range(1, 50001):
    guests.append({
        "guest_id": f"GST{i:06d}",
        "guest_name": fake.name(),
        "email": f"guest{i}@example.com",
        "phone": fake.phone_number(),
        "city": fake.city(),
        "country": "India"
    })

guests_df = pd.DataFrame(guests)

# Introduce duplicate guest profiles
duplicates = guests_df.sample(500, random_state=42).copy()

guests_df = pd.concat(
    [guests_df, duplicates],
    ignore_index=True
)

guests_df.to_csv("data/raw/guests.csv", index=False)

print("\nGuest Dataset Summary")
print("Total guest records:", len(guests_df))
print("Unique guests:", guests_df["guest_id"].nunique())
print("Duplicate records:", guests_df.duplicated().sum())
print(guests_df.head())
# Generate 150,000 booking records
bookings = []

room_types = [
    "Deluxe", "DLX", "Deluxe Room",
    "Standard", "STD", "Suite", "Premium"
]

for i in range(1, 150001):
    currency = random.choice(["INR", "USD"])

    rate = (
        random.randint(1500, 15000)
        if currency == "INR"
        else random.randint(20, 180)
    )

    bookings.append({
        "booking_id": f"BKG{i:06d}",
        "property_id": f"HTL{random.randint(1, 14):03d}",
        "guest_id": f"GST{random.randint(1, 50000):06d}",
        "room_type": random.choice(room_types),
        "booking_date": fake.date_between(
            start_date=date(2025, 1, 1),
            end_date=date(2025, 12, 31)
        ),
        "currency": currency,
        "room_rate": rate,
        "status": random.choices(
            ["Confirmed", "Cancelled"],
            weights=[90, 10]
        )[0]
    })

bookings_df = pd.DataFrame(bookings)

# Introduce missing and invalid room rates
bookings_df["room_rate"] = bookings_df["room_rate"].astype(float)
bookings_df.loc[0:499, "room_rate"] = np.nan
bookings_df.loc[500:999, "room_rate"] = -100

bookings_df.to_csv("data/raw/bookings.csv", index=False)

print("\nBooking Dataset Summary")
print("Total bookings:", len(bookings_df))
print("Missing rates:", bookings_df["room_rate"].isna().sum())
print("Invalid rates:", (bookings_df["room_rate"] < 0).sum())
print(bookings_df["currency"].value_counts())
print(bookings_df.head())
# Generate room inventory for 365 days
inventory = []

room_categories = [
    "Standard", "Deluxe", "Premium", "Suite"
]

dates = pd.date_range("2025-01-01", "2025-12-31")

for _, hotel in properties_df.iterrows():
    capacity = np.random.multinomial(
        int(hotel["total_rooms"]),
        [0.40, 0.30, 0.20, 0.10]
    )

    for day in dates:
        for room_type, total in zip(room_categories, capacity):
            occupied = random.randint(0, int(total))

            inventory.append({
                "property_id": hotel["property_id"],
                "inventory_date": day.date(),
                "room_type": room_type,
                "total_rooms": total,
                "occupied_rooms": occupied,
                "available_rooms": total - occupied
            })

inventory_df = pd.DataFrame(inventory)

inventory_df.to_csv("data/raw/inventory.csv", index=False)

print("\nRoom Inventory Dataset Summary")
print("Total inventory records:", len(inventory_df))
print("Total properties:", inventory_df["property_id"].nunique())
print("Room categories:", inventory_df["room_type"].nunique())
print(inventory_df.head())
# Generate guest stay records
confirmed = bookings_df[
    bookings_df["status"] == "Confirmed"
]

stays_df = confirmed.sample(
    n=125000,
    random_state=42
).reset_index(drop=True)

stays_df = stays_df[
    ["booking_id", "guest_id", "property_id",
     "room_type", "booking_date"]
].copy()

stays_df["stay_id"] = [
    f"STY{i:06d}" for i in range(1, 125001)
]

stays_df["check_in"] = (
    pd.to_datetime(stays_df["booking_date"])
    + pd.to_timedelta(
        np.random.randint(1, 15, 125000), unit="D"
    )
)

stays_df["stay_duration"] = np.random.randint(
    1, 8, 125000
)

stays_df["check_out"] = (
    stays_df["check_in"]
    + pd.to_timedelta(
        stays_df["stay_duration"], unit="D"
    )
)

stays_df.to_csv("data/raw/stays.csv", index=False)

print("\nGuest Stay Dataset Summary")
print("Total guest stays:", len(stays_df))
print("Unique stays:", stays_df["stay_id"].nunique())
print("Minimum stay:", stays_df["stay_duration"].min())
print("Maximum stay:", stays_df["stay_duration"].max())
print(stays_df.head())
# Generate customer review records
reviews_df = stays_df.sample(
    n=104046,
    random_state=42
).reset_index(drop=True)

reviews_df = reviews_df[
    ["stay_id", "guest_id", "property_id", "check_out"]
].copy()

reviews_df["review_id"] = [
    f"REV{i:06d}" for i in range(1, 104047)
]

reviews_df["rating"] = np.random.randint(
    1, 6, 104046
)

feedback = {
    1: "Very poor experience",
    2: "Below average service",
    3: "Average experience",
    4: "Good service and comfortable stay",
    5: "Excellent service and hospitality"
}

reviews_df["review_text"] = reviews_df["rating"].map(feedback)

reviews_df["review_date"] = (
    reviews_df["check_out"]
    + pd.to_timedelta(
        np.random.randint(1, 8, 104046), unit="D"
    )
)

# Introduce invalid ratings for quality testing
reviews_df.loc[0:299, "rating"] = 8

reviews_df.to_json(
    "data/raw/reviews.json",
    orient="records",
    date_format="iso"
)

print("\nCustomer Review Dataset Summary")
print("Total reviews:", len(reviews_df))
print("Unique reviews:", reviews_df["review_id"].nunique())
print("Invalid ratings:", (reviews_df["rating"] > 5).sum())
print(reviews_df.head())

# Final dataset summary
total_records = (
    len(properties_df)
    + len(guests_df)
    + len(bookings_df)
    + len(inventory_df)
    + len(stays_df)
    + len(reviews_df)
)

print("\n===== FINAL DATASET SUMMARY =====")
print("Hotel Properties :", len(properties_df))
print("Guest Records    :", len(guests_df))
print("Booking Records  :", len(bookings_df))
print("Room Inventory   :", len(inventory_df))
print("Guest Stays      :", len(stays_df))
print("Customer Reviews :", len(reviews_df))
print("--------------------------------")
print("TOTAL RECORDS    :", total_records)