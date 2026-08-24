import Foundation

enum AppResources {
    static func url(
        forResource name: String,
        withExtension fileExtension: String,
        subdirectory: String? = nil
    ) -> URL? {
        if let packagedBundleURL = Bundle.main.resourceURL?
            .appendingPathComponent("Mermark_Mermark.bundle"),
           let packagedBundle = Bundle(url: packagedBundleURL),
           let url = packagedBundle.url(
                forResource: name,
                withExtension: fileExtension,
                subdirectory: subdirectory
           ) {
            return url
        }

        return Bundle.module.url(
            forResource: name,
            withExtension: fileExtension,
            subdirectory: subdirectory
        )
    }
}
