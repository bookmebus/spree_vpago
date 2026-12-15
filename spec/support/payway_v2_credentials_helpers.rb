module PaywayV2CredentialsHelpers
  # Signs the string the way PayWay documents it, so specs pin each endpoint's field order.
  def payway_hash(api_key, signed_string)
    Base64.strict_encode64(OpenSSL::HMAC.digest(OpenSSL::Digest.new('sha512'), api_key, signed_string))
  end

  # Stubs the client's HTTP call and returns what was posted: [url, parsed JSON body].
  def stub_credentials_post(client, response_body: { status: { code: '00', message: 'Success!' } }, status: 200)
    posted = {}
    connection = instance_double(Faraday::Connection)
    allow(connection).to receive(:post) do |url, body|
      posted[:url] = url
      posted[:body] = JSON.parse(body)
      instance_double(Faraday::Response, body: response_body.is_a?(String) ? response_body : response_body.to_json, status: status)
    end
    allow(client).to receive(:connection).and_return(connection)
    posted
  end

  # For clients built inside a service: every new instance of `klass` gets the stubbed response.
  # Returns the list of posts, one per request.
  def stub_credentials_client(klass, response_body: { status: { code: '00', message: 'Success!' } }, error: nil)
    posts = []
    allow(klass).to receive(:new).and_wrap_original do |original, *args, **kwargs|
      client = original.call(*args, **kwargs)
      if error
        allow(client).to receive(:connection).and_raise(error)
      else
        posts << stub_credentials_post(client, response_body: response_body)
      end
      client
    end
    posts
  end

  def token_details_body(pwt:, ctid:, type: 'ABA ACCOUNT', expired_at: '2027-03-10T15:47:38.8884292+07:00', status: 1)
    {
      status: { code: '00', message: 'Success!' },
      data: {
        payment_credential: {
          ctid: ctid, pwt: pwt, type: type, token_flag: 'CITI_FLEX', source_of_fund: '*****1481',
          currency: 'USD', expired_at: expired_at, status: status
        }
      }
    }
  end
end

RSpec.configure do |config|
  config.include PaywayV2CredentialsHelpers
end
