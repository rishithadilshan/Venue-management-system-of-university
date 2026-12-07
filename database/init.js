const uvms = db.getSiblingDB("uvms");

const collections = [
    "users",
    "venues",
    "bookings",
    "bookingrequests",
    "courses",
    "departments",
    "exchangerequests",
    "notifications",
    "timeslots"
];

collections.forEach(function (name) {
    if (!uvms.getCollectionNames().includes(name)) {
        uvms.createCollection(name);
        print("Created collection: " + name);
    }
});

print("UVMS database initialization completed.");
