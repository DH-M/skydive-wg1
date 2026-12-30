enum LocalPortPlan {
    static func ports(_ published: UInt16) -> [UInt16] {
        published == 0 || published == 49152 ? [49152] : [49152, published]
    }

    static func retry(code: String, stage: String, retryable: Bool) -> Bool {
        guard retryable else { return false }
        return code == "remote_pairing_connect_failed" ||
            (code == "pair_verify_failed" && (stage == "pair_verify_transport" || stage == "pair_verify_timeout"))
    }
}
