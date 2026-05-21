import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct ChatAttachmentModifiers: ViewModifier {
    @Binding var showAttachmentOptions: Bool
    @Binding var showPhotoLibrary: Bool
    @Binding var showImageFileImporter: Bool
    @Binding var showPDFImporter: Bool
    @Binding var showCamera: Bool
    @Binding var photoPickerItems: [PhotosPickerItem]

    let supportsImages: Bool
    let supportsPDF: Bool
    let isCameraAvailable: Bool
    let onCameraImage: (UIImage) -> Void
    let onImageFileImport: (Result<[URL], Error>) -> Void
    let onPDFImport: (Result<[URL], Error>) -> Void

    func body(content: Content) -> some View {
        content
            .confirmationDialog("Add attachment", isPresented: $showAttachmentOptions, titleVisibility: .visible) {
                if supportsImages {
                    Button("Photo Library") { showPhotoLibrary = true }
                    if isCameraAvailable {
                        Button("Take Photo") { showCamera = true }
                    }
                    Button("Choose Image File") { showImageFileImporter = true }
                }
                if supportsPDF {
                    Button("PDF Document") { showPDFImporter = true }
                }
                Button("Cancel", role: .cancel) {}
            }
            .photosPicker(
                isPresented: $showPhotoLibrary,
                selection: $photoPickerItems,
                maxSelectionCount: 1,
                matching: .images
            )
            .fileImporter(
                isPresented: $showImageFileImporter,
                allowedContentTypes: [.image, .jpeg, .png, .heic, .gif],
                allowsMultipleSelection: false,
                onCompletion: onImageFileImport
            )
            .fileImporter(
                isPresented: $showPDFImporter,
                allowedContentTypes: [.pdf],
                allowsMultipleSelection: false,
                onCompletion: onPDFImport
            )
            .sheet(isPresented: $showCamera) {
                CameraImagePicker(onImagePicked: onCameraImage)
            }
    }
}
