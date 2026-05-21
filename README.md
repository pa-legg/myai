# My AI

**My AI** is a private, on-device AI chat app for iPhone and iPad. Conversations run locally using GGUF language models—no cloud inference, no account required.

Repository: [github.com/pa-legg/myai](https://github.com/pa-legg/myai)

## Features

### On-device chat
- Multi-conversation sidebar with titles and history
- Streaming responses with Markdown formatting
- Per-model chat templates (Qwen, Phi, Llama, Gemma, Mistral, and more) for reliable stop behaviour
- Optional reasoning display when models emit chain-of-thought content
- Export any conversation to Markdown in **Chat Exports**

### Models
- Download curated and discoverable **GGUF** models from [Hugging Face](https://huggingface.co)
- Device-aware model suggestions based on available RAM
- Import local `.gguf` files
- Vision-capable models supported where weights are available (with OCR/PDF fallbacks)

### Knowledge base (RAG)
- Multiple **reference libraries** as folders under `RAG/`
- Select which library is active for retrieval in chat
- Import PDF, plain text, Markdown, and images (OCR)
- Multi-file upload in one step
- On-device chunking and keyword retrieval—no embedding API calls

### Attachments
- Images (photo library, camera, files) and PDFs in chat
- Text extracted on-device for context

### Local file storage
Files are visible in the iOS Files app under **On My iPhone → My AI**:

| Folder | Purpose |
|--------|---------|
| `Models/` | Downloaded and imported GGUF models |
| `RAG/` | Reference libraries and documents |
| `Chat Exports/` | Exported chat transcripts (`.md`) |

### Privacy
- Chats and documents stay on your device
- Inference does not use cloud AI services
- Hugging Face is used only when you choose to download a model

## Requirements

- iOS 26+ (see Xcode project deployment target)
- Xcode 26+ to build
- A physical device or simulator with enough storage and RAM for your chosen models

## Build

1. Clone the repository:
   ```bash
   git clone https://github.com/pa-legg/myai.git
   cd myai
   ```
2. Open `UAI.xcodeproj` in Xcode.
3. Resolve Swift Package Manager dependencies (`llama.swift`).
4. Select the **UAI** scheme and run on a simulator or device.

## Architecture (overview)

| Area | Location |
|------|----------|
| SwiftUI views | `UAI/Views/` |
| SwiftData models | `UAI/Models/` |
| Inference & RAG | `UAI/Services/` |
| Theme & branding | `UAI/Design/` |

Key services include `LlamaInferenceService`, `ChatEngine`, `HuggingFaceService`, `RAGService`, `KnowledgeBaseStore`, and `ChatExportService`.

## Dependencies

- [llama.swift](https://github.com/mattt/llama.swift) — on-device GGUF inference via llama.cpp

## Author

Created by [Phil Legg](https://pa-legg.github.io).

## License

Copyright © Phil Legg. All rights reserved unless otherwise noted.
