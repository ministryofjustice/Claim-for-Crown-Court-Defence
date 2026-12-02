ActionDispatch::IntegrationTest.register_encoder :webmanifest, response_parser: ->(body) { JSON.parse(body) }
