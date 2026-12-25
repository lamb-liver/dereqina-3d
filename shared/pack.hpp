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
    HitZones hitZones;
    const int maxCachedClips = 4;
    bool hasPoses = false;
    std::string error;
    std::vector<int> croppedFrames;
    int specCount() const { return int(snapshots.size()); }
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
    LoadedClip idleFallback;
    std::mutex mu;
    bool decodeInto(const std::string& id, LoadedClip& out);
    void touchLocked(const std::string& id);
    void evictLocked();
};
