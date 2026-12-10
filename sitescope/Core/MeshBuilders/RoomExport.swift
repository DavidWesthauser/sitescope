import Foundation
import simd

/// Files for other 3D apps, built from a `RoomGeometry`: USDZ (Quick Look, Reality Composer, Blender) with the pinned
/// photos as textures, and OBJ with an MTL for tools that don't read USD. Coordinates stay in metres, Y up, as in AR.
/// The scan saves surface outlines, not camera images of the walls, so walls and floors are coloured, not textured.
public enum RoomExport {
    /// Colours (linear RGB) and opacity per part, close to the 3D view.
    struct Look {
        let name: String
        let color: SIMD3<Float>
        let opacity: Float
    }
    static let floor = Look(name: "Floor", color: SIMD3(0.55, 0.55, 0.58), opacity: 0.75)
    static let ceiling = Look(name: "Ceiling", color: SIMD3(0.85, 0.85, 0.87), opacity: 0.35)
    static let wall = Look(name: "Wall", color: SIMD3(0.72, 0.72, 0.75), opacity: 0.55)
    static let edge = Look(name: "Edge", color: SIMD3(0.35, 0.35, 0.38), opacity: 1)
    static func drawing(_ color: DrawingColor) -> Look {
        Look(name: color == .cyan ? "Drawing" : "Drawing_\(color.rawValue)", color: color.rgb, opacity: 1)
    }

    private static func parts(_ model: RoomGeometry) -> [(Look, TriangleMesh)] {
        ([
            (floor, model.floors), (wall, model.walls), (ceiling, model.ceilings), (edge, model.edges),
        ] + DrawingColor.allCases.compactMap { color in model.drawings[color].map { (drawing(color), $0) } })
        .filter { !$0.1.isEmpty }
    }

    /// The four corners of a pinned photo in room coordinates, counter-clockwise from bottom left, slightly in
    /// front of its surface like in AR.
    static func corners(of image: RoomGeometry.PlacedImage) -> [SIMD3<Float>] {
        let w = image.width / 2
        let h = image.height / 2
        return [SIMD3(-w, -h, 0.002), SIMD3(w, -h, 0.002), SIMD3(w, h, 0.002), SIMD3(-w, h, 0.002)]
            .map { (image.pose.matrix * SIMD4($0, 1)).xyz }
    }

    // MARK: OBJ

    /// An OBJ file and the MTL it names (`materialFile`). Photos are left out: OBJ would need separate image files.
    public static func obj(_ model: RoomGeometry, materialFile: String = "room.mtl") -> (obj: String, mtl: String) {
        var obj = "# sitescope room export, metres, Y up\nmtllib \(materialFile)\n"
        var mtl = "# sitescope room materials\n"
        var offset = 1
        for (look, mesh) in parts(model) {
            obj += "o \(look.name)\nusemtl \(look.name)\n"
            for p in mesh.positions { obj += "v \(number(p.x)) \(number(p.y)) \(number(p.z))\n" }
            for i in stride(from: 0, to: mesh.indices.count - 2, by: 3) {
                obj += "f \(Int(mesh.indices[i]) + offset) \(Int(mesh.indices[i + 1]) + offset) "
                obj += "\(Int(mesh.indices[i + 2]) + offset)\n"
            }
            offset += mesh.positions.count
            let c = look.color
            mtl += "newmtl \(look.name)\nKd \(number(c.x)) \(number(c.y)) \(number(c.z))\nd \(number(look.opacity))\n"
        }
        return (obj, mtl)
    }

    // MARK: USD

    /// A USDA layer. `textures[i]` is the package path of photo `i` (nil leaves that photo out).
    public static func usda(_ model: RoomGeometry, textures: [String?]) -> String {
        var text = """
            #usda 1.0
            (
                defaultPrim = "Room"
                metersPerUnit = 1
                upAxis = "Y"
            )

            def Xform "Room" (
                kind = "component"
            )
            {

            """
        var materials = ""
        for (look, part) in parts(model) {
            text += mesh(name: look.name, positions: part.positions, indices: part.indices, uv: nil)
            materials += material(name: look.name, color: look.color, opacity: look.opacity, texture: nil)
        }
        for (index, image) in model.images.enumerated() {
            guard index < textures.count, let texture = textures[index] else { continue }
            let name = "Photo\(index)"
            text += mesh(
                name: name, positions: corners(of: image), indices: [0, 1, 2, 0, 2, 3],
                uv: [SIMD2(0, 0), SIMD2(1, 0), SIMD2(1, 1), SIMD2(0, 1)])
            materials += material(name: name, color: SIMD3(1, 1, 1), opacity: 1, texture: texture)
        }
        text += "    def Scope \"Materials\"\n    {\n\(materials)    }\n}\n"
        return text
    }

    /// A USDZ package: the USDA layer first, then each photo (PNG or JPEG data) as a texture.
    public static func usdz(_ model: RoomGeometry, images: [Data?]) -> Data {
        var files: [(name: String, data: Data)] = []
        var textures: [String?] = []
        for (index, data) in images.enumerated() {
            guard let data, let ext = imageExtension(data) else {
                textures.append(nil)
                continue
            }
            let name = "textures/photo\(index).\(ext)"
            textures.append(name)
            files.append((name, data))
        }
        let layer = Data(usda(model, textures: textures).utf8)
        return StoredZip.archive([("room.usda", layer)] + files)
    }

    private static func mesh(name: String, positions: [SIMD3<Float>], indices: [UInt32], uv: [SIMD2<Float>]?)
        -> String
    {
        let points = positions.map { "(\(number($0.x)), \(number($0.y)), \(number($0.z)))" }.joined(separator: ", ")
        let counts = Array(repeating: "3", count: indices.count / 3).joined(separator: ", ")
        let faces = indices.prefix(indices.count / 3 * 3).map(String.init).joined(separator: ", ")
        var text = """
                def Mesh "\(name)" (
                    prepend apiSchemas = ["MaterialBindingAPI"]
                )
                {
                    uniform bool doubleSided = 1
                    int[] faceVertexCounts = [\(counts)]
                    int[] faceVertexIndices = [\(faces)]
                    point3f[] points = [\(points)]
                    uniform token subdivisionScheme = "none"
                    rel material:binding = </Room/Materials/\(name)>

            """
        if let uv {
            let st = uv.map { "(\(number($0.x)), \(number($0.y)))" }.joined(separator: ", ")
            text += "            texCoord2f[] primvars:st = [\(st)] (\n                interpolation = \"vertex\"\n"
            text += "            )\n"
        }
        return text + "        }\n\n"
    }

    private static func material(name: String, color: SIMD3<Float>, opacity: Float, texture: String?) -> String {
        let path = "/Room/Materials/\(name)"
        var text = """
                    def Material "\(name)"
                    {
                        token outputs:surface.connect = <\(path)/Surface.outputs:surface>
                        def Shader "Surface"
                        {
                            uniform token info:id = "UsdPreviewSurface"

            """
        if texture != nil {
            text += "                color3f inputs:diffuseColor.connect = <\(path)/Texture.outputs:rgb>\n"
        } else {
            text += "                color3f inputs:diffuseColor = (\(number(color.x)), \(number(color.y)), "
            text += "\(number(color.z)))\n"
        }
        text += """
                            float inputs:opacity = \(number(opacity))
                            float inputs:roughness = 0.9
                            token outputs:surface
                        }

            """
        if let texture {
            text += """
                            def Shader "Reader"
                            {
                                uniform token info:id = "UsdPrimvarReader_float2"
                                string inputs:varname = "st"
                                float2 outputs:result
                            }
                            def Shader "Texture"
                            {
                                uniform token info:id = "UsdUVTexture"
                                asset inputs:file = @\(texture)@
                                float2 inputs:st.connect = <\(path)/Reader.outputs:result>
                                float3 outputs:rgb
                            }

                """
        }
        return text + "        }\n"
    }

    /// "png" or "jpg" by the file's first bytes; other formats are not valid USDZ textures.
    static func imageExtension(_ data: Data) -> String? {
        let bytes = [UInt8](data.prefix(4))
        if bytes.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "png" }
        if bytes.starts(with: [0xFF, 0xD8, 0xFF]) { return "jpg" }
        return nil
    }

    /// Short, locale-independent numbers (millimetre precision is plenty for a scan).
    static func number(_ value: Float) -> String {
        let rounded = (value * 10000).rounded() / 10000
        return rounded == 0 ? "0" : String(format: "%.4g", locale: Locale(identifier: "en_US_POSIX"), rounded)
    }
}

/// A ZIP archive without compression, with every file's data starting at a multiple of `alignment` bytes, as USDZ
/// requires (64). The padding goes into each local header's extra field.
public enum StoredZip {
    public static func archive(_ files: [(name: String, data: Data)], alignment: Int = 64) -> Data {
        var out = Data()
        var central = Data()
        for file in files {
            let name = Data(file.name.utf8)
            let crc = crc32(file.data)
            let offset = out.count
            let headerLength = 30 + name.count
            let padding = (alignment - (offset + headerLength + 4) % alignment) % alignment
            // Local header.
            out.append(le32(0x0403_4b50))
            out.append(le16(20))  // Version needed.
            out.append(le16(0))  // Flags.
            out.append(le16(0))  // Stored.
            out.append(le16(0))  // Time.
            out.append(le16(0x21))  // Date (1980-01-01).
            out.append(le32(crc))
            out.append(le32(UInt32(file.data.count)))
            out.append(le32(UInt32(file.data.count)))
            out.append(le16(UInt16(name.count)))
            out.append(le16(UInt16(4 + padding)))
            out.append(name)
            // Extra field: an unknown id the readers skip, holding the padding.
            out.append(le16(0x1986))
            out.append(le16(UInt16(padding)))
            out.append(Data(count: padding))
            out.append(file.data)
            // Central directory entry.
            central.append(le32(0x0201_4b50))
            central.append(le16(20))
            central.append(le16(20))
            central.append(le16(0))
            central.append(le16(0))
            central.append(le16(0))
            central.append(le16(0x21))
            central.append(le32(crc))
            central.append(le32(UInt32(file.data.count)))
            central.append(le32(UInt32(file.data.count)))
            central.append(le16(UInt16(name.count)))
            central.append(le16(0))  // Extra.
            central.append(le16(0))  // Comment.
            central.append(le16(0))  // Disk.
            central.append(le16(0))  // Internal attributes.
            central.append(le32(0))  // External attributes.
            central.append(le32(UInt32(offset)))
            central.append(name)
        }
        let centralOffset = out.count
        out.append(central)
        out.append(le32(0x0605_4b50))
        out.append(le16(0))
        out.append(le16(0))
        out.append(le16(UInt16(files.count)))
        out.append(le16(UInt16(files.count)))
        out.append(le32(UInt32(central.count)))
        out.append(le32(UInt32(centralOffset)))
        out.append(le16(0))
        return out
    }

    private static let table: [UInt32] = (0..<256).map { n in
        var c = UInt32(n)
        for _ in 0..<8 { c = c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }
    public static func crc32(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for byte in data { c = table[Int((c ^ UInt32(byte)) & 0xFF)] ^ (c >> 8) }
        return c ^ 0xFFFF_FFFF
    }
    private static func le16(_ v: UInt16) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
    private static func le32(_ v: UInt32) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
}
