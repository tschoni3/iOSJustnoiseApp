import Metal
import simd
import Foundation

/// A shared pipeline for Home and onboarding. The surface only redraws
/// when lighting, carousel position or the phone's viewing angle changes.
final class HomeZapRenderer {
    static let shared = Task.detached(priority: .userInitiated) { () -> HomeZapRenderer? in
        guard let device = MTLCreateSystemDefaultDevice(),
              let url = Bundle.main.url(forResource: "HomeZap", withExtension: "bin"),
              let mesh = try? Data(contentsOf: url) else { return nil }
        return try? HomeZapRenderer(device: device, mesh: mesh)
    }

    let device: MTLDevice
    let sampleCount: Int
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let depth: MTLDepthStencilState
    private let vertices: MTLBuffer
    private let indices: MTLBuffer
    private let indexCount: Int

    init?(device: MTLDevice, mesh: Data) throws {
        // prepare-home-zap.py writes a vertex count, signed normalized short4 pairs, then UInt16 indices.
        guard mesh.count >= 4 else { return nil }
        let count = Int(mesh.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
        let start = 4 + count * 16
        guard count > 0, start < mesh.count, (mesh.count - start).isMultiple(of: 6),
              let vertices = mesh.withUnsafeBytes({ bytes in
                  device.makeBuffer(bytes: bytes.baseAddress! + 4, length: start - 4)
              }),
              let indices = mesh.withUnsafeBytes({ bytes in
                  device.makeBuffer(bytes: bytes.baseAddress! + start, length: mesh.count - start)
              }),
              let queue = device.makeCommandQueue() else { return nil }
        self.device = device
        self.queue = queue
        self.vertices = vertices
        self.indices = indices
        indexCount = (mesh.count - start) / 2
        sampleCount = device.supportsTextureSampleCount(4) ? 4 : 1

        let library = try device.makeLibrary(source: Self.shader, options: nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "zapVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "zapFinish")
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        descriptor.depthAttachmentPixelFormat = .depth32Float
        descriptor.rasterSampleCount = sampleCount
        pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        let test = MTLDepthStencilDescriptor()
        test.depthCompareFunction = .less
        test.isDepthWriteEnabled = true
        guard let depth = device.makeDepthStencilState(descriptor: test) else { return nil }
        self.depth = depth
    }

    func render(pass: MTLRenderPassDescriptor, angle: Float, light: SIMD3<Float>,
                tilt: SIMD2<Float> = .zero) -> MTLCommandBuffer? {
        guard let command = queue.makeCommandBuffer(),
              let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        var settings = SIMD4<Float>(light, angle)
        var tilt = tilt
        encoder.setRenderPipelineState(pipeline)
        encoder.setDepthStencilState(depth)
        encoder.setCullMode(.back)
        encoder.setFrontFacing(.counterClockwise)
        encoder.setVertexBuffer(vertices, offset: 0, index: 0)
        encoder.setVertexBytes(&settings, length: MemoryLayout.size(ofValue: settings), index: 1)
        encoder.setFragmentBytes(&settings, length: MemoryLayout.size(ofValue: settings), index: 1)
        encoder.setVertexBytes(&tilt, length: MemoryLayout.size(ofValue: tilt), index: 2)
        encoder.setFragmentBytes(&tilt, length: MemoryLayout.size(ofValue: tilt), index: 2)
        encoder.drawIndexedPrimitives(type: .triangle, indexCount: indexCount, indexType: .uint16,
                                      indexBuffer: indices, indexBufferOffset: 0)
        encoder.endEncoding()
        return command
    }

    // Orthographic studio view. Leave room around the mesh for the thickness
    // of the case as the disc passes through its edge-on position.
    static let canvasScale: CGFloat = 1.10

    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;

    struct Vertex { short4 point, normal; };
    struct Surface {
        float4 clip [[position]];
        float4 local;
        float3 normal;
        float3 world;
        float axialNormal;
    };

    float3 turn(float3 p, float angle, float pitch) {
        float c = cos(angle), s = sin(angle);
        float3 q = float3(c*p.x + s*p.z, p.y, c*p.z - s*p.x);
        q.yz = float2(cos(pitch)*q.y - sin(pitch)*q.z, sin(pitch)*q.y + cos(pitch)*q.z);
        return float3(q.x, 0.966*q.y + 0.259*q.z, 0.966*q.z - 0.259*q.y);
    }

    vertex Surface zapVertex(uint id [[vertex_id]], const device Vertex *mesh [[buffer(0)]],
                             constant float4 &settings [[buffer(1)]],
                             constant float2 &tilt [[buffer(2)]]) {
        Surface v;
        v.local = float4(mesh[id].point) / 32767.0;
        v.world = turn(v.local.xyz, settings.w + tilt.x, tilt.y);
        float3 normal = float3(mesh[id].normal.xyz) / 32767.0;
        v.axialNormal = normal.z;
        v.normal = turn(normal, settings.w + tilt.x, tilt.y);
        v.clip = float4(v.world.xy / \(canvasScale), 0.5 - 0.4*v.world.z, 1);
        return v;
    }

    fragment float4 zapFinish(Surface v [[stage_in]], constant float4 &settings [[buffer(1)]],
                              constant float2 &tilt [[buffer(2)]]) {
        float3 p = v.local.xyz;
        float3 n = normalize(v.normal);
        float r = length(p.xy);
        float3 key = normalize(float3(-0.54, 0.80, 0.46));
        float diffuse = saturate(dot(n, key));
        float3 reflection = reflect(float3(0,0,-1), n);
        float strip = pow(saturate(dot(reflection, normalize(float3(-0.84,0.42,0.4)))), 9.0);
        float bounce = pow(saturate(dot(reflection, normalize(float3(0.82,-0.5,0.3)))), 12.0);
        float3 accent = settings.xyz;
        float3 tint = float3(0.96, 0.98, 1.0);
        float graze = pow(1.0 - saturate(n.z), 3.0);
        // A broad studio reflection sweeps across the lid as the phone tilts.
        float2 reflected = v.world.xy + 2.4 * float2(tilt.x, -tilt.y);
        float top = smoothstep(-1.0, 1.3, dot(reflected, float2(-0.56, 0.88)));
        float3 color = tint*(0.043 + 0.090*diffuse + top*(0.05 + 0.14*diffuse)
                            + 0.18*strip + 0.08*bounce + 0.025*graze);
        float fill = smoothstep(-0.6, 1.2, v.world.x - v.world.y);
        color += accent * 0.01 * fill;

        if (v.local.w > 0.5) {
            // The lid's recessed mark is cut into the original mesh.
            if (r < 0.42 && p.z < 0.355) {
                float wall = smoothstep(0.313, 0.316, p.z);
                float lip = smoothstep(0.322, 0.355, p.z);
                color *= mix(0.58, 0.12 + 0.65*lip, wall);
                color += lip * (0.32*diffuse + 0.04);
            } else {
                float softbox = pow(top, 2.0) * saturate(n.z);
                color += 0.085*softbox;
                color += 0.08 * softbox * smoothstep(0.82, 0.846, r);
                color += 0.036 * accent * fill * smoothstep(0.83, 0.847, r);
                color *= 1.0 - 0.66*smoothstep(0.86, 0.885, r);
            }
        } else if (abs(v.axialNormal) < 0.01 && r > 0.96) {
            // Shade the whole fluted wall by its normals. A radial highlight
            // would pick out just the peaks and leave a dotted outline.
            float side = saturate(dot(n, normalize(float3(-0.88, -0.22, 0.43))));
            color = tint*(0.047 + 0.12*diffuse + 0.055*top + 0.066*side + 0.04*strip);
            color += accent * 0.045 * fill * (1.0 - smoothstep(-0.36, 0.33, p.z));
        } else if (p.z > 0.0) {
            // Contact occlusion in the channel between the lid and the grip.
            color *= 0.19 + 0.81*smoothstep(0.892, 0.924, r);
        }

        // Fine, object-space powder coat so the grain turns with the disc.
        float3 seed = fract(floor(p*480.0) * float3(0.1031,0.1030,0.0973));
        seed += dot(seed, seed.yzx + 33.33);
        float grain = fract((seed.x + seed.y) * seed.z) - 0.5;
        return float4(color + grain*0.033, 1.0);
    }
    """
}
