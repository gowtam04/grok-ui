import XCTest
import GrokBridge
import GrokDomain

/// Phase 6/8 tests for `AuthService` auth-file probe and `check()` contract.
///
/// `check()` must never throw. Login/logout are process-backed; unit tests cover
/// pure mapping + protocol surface. Process capture uses injected `AuthFileReading`.
final class AuthServiceTests: XCTestCase {

    private let fixedDate = Date(timeIntervalSince1970: 1_700_000_000)

    // MARK: - Auth file probe (via AuthService.check)

    func testCheckMissingAuthFileIsNotAuthenticated() async {
        let reader = StubAuthFileReader(result: .success(nil))
        let service = AuthService(
            grokPath: "",
            authFileReader: reader,
            now: { self.fixedDate }
        )

        let snapshot = await service.check()
        XCTAssertEqual(snapshot.status, .notAuthenticated)
        XCTAssertNil(snapshot.detailMessage)
        XCTAssertNil(snapshot.usernameOrHint)
        XCTAssertEqual(snapshot.checkedAt, fixedDate)
    }

    func testCheckValidAuthFileIsAuthenticatedWithEmailHint() async {
        // Shape mirrors real ~/.grok/auth.json (secrets as placeholders only).
        let json = """
        {
          "https://auth.x.ai::client-id": {
            "key": "PLACEHOLDER_KEY",
            "auth_mode": "oidc",
            "user_id": "user-uuid-1",
            "email": "user@example.com",
            "first_name": "Ada",
            "principal_type": "User",
            "expires_at": "2099-01-01T00:00:00Z",
            "oidc_issuer": "https://auth.x.ai"
          }
        }
        """
        let reader = StubAuthFileReader(result: .success(Data(json.utf8)))
        let service = AuthService(
            grokPath: "",
            authFileReader: reader,
            now: { self.fixedDate }
        )

        let snapshot = await service.check()
        XCTAssertEqual(snapshot.status, .authenticated)
        XCTAssertEqual(snapshot.usernameOrHint, "user@example.com")
        XCTAssertNil(snapshot.detailMessage)
        XCTAssertEqual(snapshot.checkedAt, fixedDate)
    }

    func testCheckAuthFileFallsBackToUserIdHint() async {
        let json = """
        {
          "entry": {
            "auth_mode": "oidc",
            "user_id": "uid-42",
            "key": "x"
          }
        }
        """
        let reader = StubAuthFileReader(result: .success(Data(json.utf8)))
        let service = AuthService(
            grokPath: "",
            authFileReader: reader,
            now: { self.fixedDate }
        )

        let snapshot = await service.check()
        XCTAssertEqual(snapshot.status, .authenticated)
        XCTAssertEqual(snapshot.usernameOrHint, "uid-42")
    }

    func testCheckAuthFileWithOnlyCredentialMarkersIsAuthenticated() async {
        let json = """
        {
          "entry": {
            "auth_mode": "oidc",
            "refresh_token": "PLACEHOLDER"
          }
        }
        """
        let reader = StubAuthFileReader(result: .success(Data(json.utf8)))
        let service = AuthService(
            grokPath: "",
            authFileReader: reader,
            now: { self.fixedDate }
        )

        let snapshot = await service.check()
        XCTAssertEqual(snapshot.status, .authenticated)
        XCTAssertNil(snapshot.usernameOrHint)
    }

    func testCheckEmptyObjectIsNotAuthenticated() async {
        let reader = StubAuthFileReader(result: .success(Data("{}".utf8)))
        let service = AuthService(
            grokPath: "",
            authFileReader: reader,
            now: { self.fixedDate }
        )

        let snapshot = await service.check()
        XCTAssertEqual(snapshot.status, .notAuthenticated)
    }

    func testCheckInvalidJSONIsError() async {
        let reader = StubAuthFileReader(result: .success(Data("not-json{".utf8)))
        let service = AuthService(
            grokPath: "",
            authFileReader: reader,
            now: { self.fixedDate }
        )

        let snapshot = await service.check()
        XCTAssertEqual(snapshot.status, .error)
        XCTAssertEqual(snapshot.detailMessage, "auth file is not valid JSON")
    }

    func testCheckReadFailureIsError() async {
        let reader = StubAuthFileReader(result: .failure(TestIOError.readFailed))
        let service = AuthService(
            grokPath: "",
            authFileReader: reader,
            now: { self.fixedDate }
        )

        let snapshot = await service.check()
        XCTAssertEqual(snapshot.status, .error)
        XCTAssertEqual(snapshot.detailMessage, "Could not read auth status")
    }

    func testCheckNeverThrows() async {
        // Even with a broken reader + empty path, check must return a snapshot.
        let reader = StubAuthFileReader(result: .failure(TestIOError.readFailed))
        let service = AuthService(grokPath: "/nonexistent/grok", authFileReader: reader)
        let snapshot = await service.check()
        XCTAssertTrue(
            snapshot.status == .error
                || snapshot.status == .notAuthenticated
                || snapshot.status == .authenticated
        )
    }

    // MARK: - Protocol / construction

    func testAuthServiceProtocolSurface() {
        let service: any AuthServiceProtocol = AuthService(
            grokPath: "/usr/local/bin/grok",
            authFileReader: StubAuthFileReader(result: .success(nil))
        )
        _ = service
    }

    func testLoginWithEmptyPathThrows() async {
        let service = AuthService(
            grokPath: "   ",
            authFileReader: StubAuthFileReader(result: .success(nil))
        )
        do {
            try await service.login()
            XCTFail("Expected throw")
        } catch let error as BridgeError {
            guard case .processFailed(let detail) = error else {
                return XCTFail("Expected processFailed, got \(error)")
            }
            XCTAssertTrue(detail.contains("empty"), detail)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testLogoutWithEmptyPathThrows() async {
        let service = AuthService(
            grokPath: "",
            authFileReader: StubAuthFileReader(result: .success(nil))
        )
        do {
            try await service.logout()
            XCTFail("Expected throw")
        } catch let error as BridgeError {
            guard case .processFailed = error else {
                return XCTFail("Expected processFailed, got \(error)")
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    // MARK: - BridgeError.inspectFailed

    func testInspectFailedErrorDescription() {
        let error = BridgeError.inspectFailed(detail: "exit 1")
        XCTAssertEqual(error.errorDescription, "grok inspect failed: exit 1")
    }
}

// MARK: - Stubs

private enum TestIOError: Error {
    case readFailed
}

private struct StubAuthFileReader: AuthFileReading, Sendable {
    let result: Result<Data?, Error>

    func readAuthFile() throws -> Data? {
        try result.get()
    }
}
