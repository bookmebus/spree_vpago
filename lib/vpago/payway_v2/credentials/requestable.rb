require 'faraday'

module Vpago
  module PaywayV2
    module Credentials
      # Signing and JSON transport shared by the PayWay Credentials on File (v3) endpoints.
      # Includers provide `host`, `api_key`, `path`, `hash_fields` and `params`.
      module Requestable
        attr_reader :response

        def call
          @response = connection.post(url, request_body.to_json)
          self
        end

        def url = "#{host}/#{path}"

        def request_body
          params.merge(hash: hash_hmac(*hash_fields))
        end

        # Each endpoint signs its own field order (see the PayWay docs for each one); a nil
        # optional field contributes an empty string, as PayWay's own samples do.
        def hash_hmac(*fields)
          Base64.strict_encode64(OpenSSL::HMAC.digest(OpenSSL::Digest.new('sha512'), api_key, fields.join))
        end

        # PayWay v3 docs don't publish response bodies; the v1/v2 APIs we already call answer
        # `{ status: { code: '00' } }` on success, so that is what this expects until ABA confirms.
        def success?
          status = json_response['status']
          status.is_a?(Hash) && status['code'].to_s == '00'
        end

        def error_message
          status = json_response['status']
          status['message'] if status.is_a?(Hash)
        end

        def json_response
          @json_response ||= begin
            parsed = JSON.parse(@response.body.to_s)
            parsed.is_a?(Hash) ? parsed : { 'raw_body' => parsed }
          rescue JSON::ParserError
            # Kept so logs show what the gateway actually returned.
            { 'raw_body' => @response.body.to_s[0, 2000], 'http_status' => @response.status }
          end
        end

        # Reads a field whether PayWay returns it at the top level or under `data`.
        def response_value(key)
          json_response[key].presence || json_response['data'].try(:[], key)
        end

        # Without timeouts Net::HTTP waits up to 60s to connect and 60s to read, holding the
        # worker thread (link callbacks and saved-item charges share the payment_processing queue).
        def connection
          Faraday::Connection.new(headers: { 'Content-Type' => 'application/json' }) do |faraday|
            faraday.options.open_timeout = Vpago::HttpTimeouts::OPEN_TIMEOUT
            faraday.options.timeout = Vpago::HttpTimeouts::TIMEOUT
          end
        end

        def strict_base64(value)
          Base64.strict_encode64(value) if value.present?
        end
      end
    end
  end
end
