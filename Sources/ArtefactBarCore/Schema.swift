/// The manifest format is the public contract between a sync adapter and the app.
public enum ManifestSchema {
    /// The value of the manifest's `schema` field that this version of the app writes.
    public static let current = "artefact-bar.manifest.v2"
    /// Every value this version reads. v1 is v2 without `order` and with `updated_on` always set.
    public static let readable = ["artefact-bar.manifest.v1", current]
}
