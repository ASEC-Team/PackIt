# **PackIt**

PackIt is a highly flexible, schema-based serialization framework engineered for long-term data persistence and backward compatibility. Designed to sanitize and compress data efficiently, PackIt supports extensible serialization **Modes** and **Engines**, allowing developers to build custom implementations tailored to their specific technical requirements.

This project is currently in **Beta**. Please reach out to contact us regarding any bugs you encounter, or if you would like to collaborate on developing new engines and features!

**[Documentation](https://asec-team.github.io/PackIt/)** | **[Download](https://github.com/ASEC-Team/PackIt/releases/latest)** | **[Changelog](https://asec-team.github.io/PackIt/Changelog/)** | **[DevForum](https://devforum.roblox.com/t/packit-flexible-schematized-binary-serialization-sanitization-compression-and-more-intelligent-data-pipelines/4725177)**

---

## Example
```luau
local PackIt = require(game.ReplicatedStorage.PackIt)

-- 1. Describe your data once
local Profile = PackIt.dict("Profile")
    :uint("Coins", { Size = "DWORD", Default = 100 })
    :uint("Level", { Size = "WORD", Default = 1 })
    :varchar("Title", { Default = "Rookie" })
    :Build()

-- 2. A new player starts from the defaults
local data = Profile:Template()
data.Coins += 50

-- 3. Save it as a small buffer. Nested lets you add fields later
local saved = Profile:Serialize(data, { Mode = "Nested" })

-- 4. Load it back: checked, and migrated if the schema has changed since
local loaded = Profile:Load(saved)
print(loaded.Coins, loaded.Title) --> 150 Rookie
```

## Installation
Download `PackIt.rbxm` from the [latest release](https://github.com/ASEC-Team/PackIt/releases/latest) and put it in `ReplicatedStorage`.

> **Updating a live game from Release-6 or older?** Those servers cannot read what Engine 2 writes. Publish the update with `Engine = 1` first, then remove the option once no old server is left. [How to roll it out](https://asec-team.github.io/PackIt/API/#versioning)

---

### **Performance & Compression**
PackIt writes data **74% to 80% smaller** than standard JSON encoding. With Roblox's native buffer compression it reaches **91% to 92% smaller** than JSON.

Engine 2 saves and loads a large profile about as fast as `JSONEncode` and `JSONDecode`, while it checks every value. See [Performance](https://asec-team.github.io/PackIt/Performance/) for the measurements.

### **Networking**
Use the same schema for saves and remotes. Send only the fields that changed with `:Patch()`, and put them into the other side's copy with `:Apply()`.

**[FortRoute](https://github.com/ASEC-Team/FortRoute)**, our secure networking framework, supports PackIt natively: give a route a schema, and its calls are validated, sanitized and serialized for you.

### **Extensibility & Community Contributions**
The framework is engineered from the ground up for high extensibility, allowing developers to scale its core capabilities effortlessly. Because the architecture decouples structural design from the underlying serialization logic, the community can easily implement and integrate custom **Engines**, **Modes**, and specialized **Data Types**. This ensures that PackIt can adapt to unique project demands and evolve alongside community-driven innovations.

---

More products at [ASEC Team](https://asec-team.github.io/).
