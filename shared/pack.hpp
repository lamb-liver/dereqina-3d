#pragma once
#include "physics.hpp"
#include <cstdint>
#include <map>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

struct PackClipSpec {
    std::string id, file, maskFile;
    int frames = 0;
    double fps = 15;
    bool loop = false, seated = false;
    double angle = 0;
    int width = 0, height = 0, maskWidth = 0, maskHeight = 0;
    std::vector<std::string> frameFiles;
};

struct PackManifest {
    std::string schema, label, physicsMode;
    double fps = 15;
    int canonicalPt = 144;
    std::vector<int> sizesPt;
    int frameWidth = 288, frameHeight = 312, maskWidth = 144, maskHeight = 156;
    uint8_t alphaThreshold = 24;
    double footYFrac = 0.0321, seatYFrac = 0.3158, sitXFrac = 0.48;
    std::vector<PackClipSpec> clips;
};

struct CharacterZone {
    std::string name;
    double standMinY = 0, standMaxY = 1;
    double seatMinY = 0, seatMaxY = 1;
    double minX = 0, maxX = 1;
    std::string action = "click";
    std::string dialogue;
};

struct RgbaImage {
    int w = 0, h = 0;
    std::vector<uint8_t> px; // RGBA
};

struct LoadedClip {
    PackClipSpec spec;
    std::vector<RgbaImage> images;
    std::vector<uint8_t> mask;
    bool opaque(int frame, double normX, double normYFromBottom, bool flippedX, uint8_t threshold) const;
    double alpha(int frame, double x, double yFromBottom, bool flipped) const;
};

class PetPack {
public:
    std::string rootURL;
    std::string extrasURL;
    PackManifest manifest;
    std::string characterId = "dereqina";
    std::string characterName = "德蕾琪娜";
    std::string characterVersion;
    HitZones hitZones;
    std::vector<CharacterZone> characterZones;
    std::string packDialogue, dialogueWarning;
    const int maxCachedClips = 4;
    bool hasPoses = false;
    bool externalGrab = false;
    bool hasDragWind() const {
        auto it = snapshots.find("wind");
        return it != snapshots.end() && it->second.spec.frames == 240;
    }
    std::string error;
    std::vector<int> croppedFrames;
    int specCount() const { return int(snapshots.size()); }
    bool hasRightGait() const { return hasClip("rightstart") && hasClip("rightwalk") && hasClip("rightstop"); }
    bool hasClip(const std::string& id) const { return snapshots.count(id) != 0; }
    int cachedClipCount();
    int stretchLimit() const;
    bool stretchEnabled() const;
    std::string stretchNote() const;

    bool load(const std::string& packDir, const std::string& extrasDir);
    void adopt(PetPack& other);
    LoadedClip& clip(const std::string& id);
    void prefetch(const std::string& id);
    void setActiveClip(const std::string& id);
    void trimCache();

    struct Snapshot {
        PackClipSpec spec;
        std::vector<std::vector<uint8_t>> frames;
        std::vector<uint8_t> compressedMask;
        std::vector<int> cropped;
    };

private:
    std::map<std::string, Snapshot> snapshots;
    std::map<std::string, LoadedClip> cache;
    std::vector<std::string> lruOrder;
    std::vector<std::string> pinned{"idle"};
    std::map<std::string, bool> failed;
    std::mutex mu;
    bool decodeInto(const std::string& id, LoadedClip& out);
    void touchLocked(const std::string& id);
    void evictLocked();
};

inline const CharacterZone* matchCharacterZone(double x, double y, bool seated, const std::vector<CharacterZone>& zones) {
    for (const auto& zone : zones) {
        double y0 = seated ? zone.seatMinY : zone.standMinY;
        double y1 = seated ? zone.seatMaxY : zone.standMaxY;
        if (y + 1e-12 >= y0 && y - 1e-12 <= y1 && x + 1e-12 >= zone.minX && x - 1e-12 <= zone.maxX)
            return &zone;
    }
    return nullptr;
}

inline PetTouch touchPack(double x, double y, bool seated, const PetPack& pack) {
    if (!pack.characterZones.empty()) {
        if (auto* zone = matchCharacterZone(x, y, seated, pack.characterZones))
            return zone->action == "headPat" ? PetTouch::Head : touchFromName(zone->name);
        return PetTouch::Coat;
    }
    return touchZone(x, y, seated, pack.hitZones);
}

inline std::string touchDialogueKey(double x, double y, bool seated, const PetPack& pack) {
    if (!pack.characterZones.empty()) {
        if (auto* zone = matchCharacterZone(x, y, seated, pack.characterZones))
            return zone->dialogue.empty() ? zone->name : zone->dialogue;
        return "coat";
    }
    switch (touchZone(x, y, seated, pack.hitZones)) {
    case PetTouch::Head: return "head";
    case PetTouch::Beret: return "beret";
    case PetTouch::Shoulder: return "shoulder";
    case PetTouch::LeftShoe: return "leftShoe";
    case PetTouch::RightShoe: return "rightShoe";
    case PetTouch::Coat: return "coat";
    }
    return "coat";
}
