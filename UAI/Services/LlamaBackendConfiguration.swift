import Foundation
import LlamaSwift

/// Configures llama.cpp for on-device inference with Metal GPU acceleration on Apple platforms.
enum LlamaBackendConfiguration {
    /// Must run before `llama_backend_init()`.
    static func prepareBackend() {
        configureMetalEnvironment()
    }

    static var usesMetalAcceleration: Bool {
        llama_supports_gpu_offload()
    }

    /// Metal is used for GPU offload; residency sets may be disabled on physical devices (see `configureMetalEnvironment`).
    static var metalDescription: String {
        usesMetalAcceleration ? "Metal GPU" : "CPU"
    }

    static func makeModelParams() -> llama_model_params {
        var params = llama_model_default_params()
        params.use_mmap = true
        params.use_mlock = false

        if usesMetalAcceleration {
            params.n_gpu_layers = 999
        } else {
            params.n_gpu_layers = 0
        }

        return params
    }

    static func makeContextParams(contextLength: Int) -> llama_context_params {
        var params = llama_context_default_params()
        let ctx = UInt32(min(max(contextLength, 512), 8192))
        params.n_ctx = ctx
        params.n_batch = min(ctx, 512)
        params.n_ubatch = params.n_batch

        let threadCount = Int32(max(1, min(ProcessInfo.processInfo.activeProcessorCount, 4)))
        params.n_threads = threadCount
        params.n_threads_batch = threadCount

        if usesMetalAcceleration {
            params.offload_kqv = true
            params.op_offload = true
            params.flash_attn_type = LLAMA_FLASH_ATTN_TYPE_AUTO
        } else {
            params.offload_kqv = false
            params.op_offload = false
            params.flash_attn_type = LLAMA_FLASH_ATTN_TYPE_DISABLED
        }

        return params
    }

    static func loadModel(from path: String) -> OpaquePointer? {
        let params = makeModelParams()
        return llama_model_load_from_file(path, params)
    }

    // MARK: - Metal environment

    /// llama.cpp enables Metal "residency sets" when built with a recent SDK. They require iOS 18+
    /// and hardware support; on physical devices without support, `MTLDebugDevice` aborts in
    /// `ggml_metal_buffer_rset_init`. Setting `GGML_METAL_NO_RESIDENCY` keeps Metal GPU offload
    /// but uses the older buffer path (see ggml-metal-device.m).
    private static func configureMetalEnvironment() {
        #if os(iOS) && !targetEnvironment(simulator)
        setenv("GGML_METAL_NO_RESIDENCY", "1", 1)
        #endif
    }
}
