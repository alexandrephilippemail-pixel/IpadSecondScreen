import UIKit
import Darwin

class ViewController: UIViewController {

    private let imageView = UIImageView()
    private let statusLabel = UILabel()
    private let port: UInt16 = 5000
    private var serverSocket: Int32 = -1
    private var isRunning = true

    override var prefersStatusBarHidden: Bool { return true }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        UIApplication.shared.isIdleTimerDisabled = true

        imageView.frame = view.bounds
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        imageView.contentMode = .scaleAspectFit
        view.addSubview(imageView)

        statusLabel.frame = view.bounds
        statusLabel.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        statusLabel.textAlignment = .center
        statusLabel.textColor = .lightGray
        statusLabel.numberOfLines = 0
        statusLabel.text = "En attente du Mac via USB (port \(port))..."
        view.addSubview(statusLabel)

        DispatchQueue.global(qos: .userInteractive).async { [weak self] in
            self?.startServer()
        }
    }

    deinit {
        isRunning = false
        if serverSocket >= 0 { close(serverSocket) }
    }

    private func startServer() {
        serverSocket = socket(AF_INET, SOCK_STREAM, 0)
        guard serverSocket >= 0 else {
            updateStatus("Erreur lors de la création du socket.")
            return
        }

        var yes: Int32 = 1
        setsockopt(serverSocket, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr.s_addr = INADDR_ANY.bigEndian

        let bindResult = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(serverSocket, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }

        guard bindResult == 0 else {
            updateStatus("Erreur bind sur le port \(port).")
            return
        }

        guard listen(serverSocket, 1) == 0 else {
            updateStatus("Erreur d'écoute.")
            return
        }

        while isRunning {
            updateStatus("En attente du Mac via USB (port \(port))...")
            let clientSocket = accept(serverSocket, nil, nil)
            if clientSocket < 0 { continue }

            updateStatus(nil)
            handleClient(socket: clientSocket)
            close(clientSocket)
        }
    }

    private func handleClient(socket: Int32) {
        var sizeBuffer = [UInt8](repeating: 0, count: 4)

        while isRunning {
            guard readExact(from: socket, into: &sizeBuffer, count: 4) else { break }

            let imageSize =
                (UInt32(sizeBuffer[0]) << 24) |
                (UInt32(sizeBuffer[1]) << 16) |
                (UInt32(sizeBuffer[2]) << 8)  |
                 UInt32(sizeBuffer[3])

            guard imageSize > 0 && imageSize < 25_000_000 else { break }

            var imageData = Data(count: Int(imageSize))
            let ok = imageData.withUnsafeMutableBytes { rawPtr -> Bool in
                guard let base = rawPtr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return false }
                return readExact(from: socket, into: base, count: Int(imageSize))
            }
            if !ok { break }

            if let image = UIImage(data: imageData) {
                DispatchQueue.main.async { [weak self] in
                    self?.imageView.image = image
                }
            }
        }

        DispatchQueue.main.async { [weak self] in
            self?.imageView.image = nil
        }
    }

    private func readExact(from socket: Int32, into buffer: UnsafeMutablePointer<UInt8>, count: Int) -> Bool {
        var totalRead = 0
        while totalRead < count {
            let n = recv(socket, buffer.advanced(by: totalRead), count - totalRead, 0)
            if n <= 0 { return false }
            totalRead += n
        }
        return true
    }

    private func updateStatus(_ text: String?) {
        DispatchQueue.main.async { [weak self] in
            self?.statusLabel.isHidden = (text == nil)
            self?.statusLabel.text = text
        }
    }
}
