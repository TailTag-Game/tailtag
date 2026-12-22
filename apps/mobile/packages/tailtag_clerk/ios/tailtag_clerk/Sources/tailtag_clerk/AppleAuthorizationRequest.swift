import AuthenticationServices
import UIKit

/// Shows one Apple sheet and returns its credential (#561).
///
/// ClerkKit's own Apple helper is internal and drops the authorization code, so
/// the account deletion flow needs this one. It asks for no name and no email
/// address, and it never touches the Clerk session.
@MainActor
final class AppleAuthorizationRequest: NSObject {
    private var continuation: CheckedContinuation<ASAuthorizationAppleIDCredential, Error>?
    /// Kept until the sheet ends, because Apple's delegate reference is weak.
    private var controller: ASAuthorizationController?

    /// Asks Apple to authorize `userID` again. Apple treats the ID as a hint, so
    /// the caller must compare the returned user.
    func perform(userID: String) async throws -> ASAuthorizationAppleIDCredential {
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.user = userID
        request.requestedScopes = []
        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = self
        controller.presentationContextProvider = self
        self.controller = controller
        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            controller.performRequests()
        }
    }

    private func finish(_ result: Result<ASAuthorizationAppleIDCredential, Error>) {
        continuation?.resume(with: result)
        continuation = nil
        controller = nil
    }
}

extension AppleAuthorizationRequest: ASAuthorizationControllerDelegate {
    func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithAuthorization authorization: ASAuthorization
    ) {
        guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential else {
            finish(.failure(ASAuthorizationError(.invalidResponse)))
            return
        }
        finish(.success(credential))
    }

    func authorizationController(
        controller: ASAuthorizationController, didCompleteWithError error: Error
    ) {
        finish(.failure(error))
    }
}

extension AppleAuthorizationRequest: ASAuthorizationControllerPresentationContextProviding {
    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        return windows.first(where: \.isKeyWindow) ?? ASPresentationAnchor()
    }
}
