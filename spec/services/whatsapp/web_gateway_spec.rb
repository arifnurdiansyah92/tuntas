require 'rails_helper'

describe Whatsapp::WebGateway do
  around { |example| with_modified_env(WHATSAPP_WEB_GATEWAY_SECRET: 'test-secret') { example.run } }

  describe '.valid_signature?' do
    # Same vector as the gateway's TestSignatureVector (services/wa-gateway).
    let(:signature) { 'sha256=5297d079e42d769d3f8d4dcdf9c8d170c1237fd428d7e97e46338c5948493419' }

    it 'accepts the signature the gateway computes for a fresh timestamp' do
      travel_to Time.zone.at(1_765_260_000) do
        expect(described_class.valid_signature?(timestamp: '1765260000', body: '{"event":"session"}', signature: signature)).to be(true)
      end
    end

    it 'rejects a tampered body' do
      travel_to Time.zone.at(1_765_260_000) do
        expect(described_class.valid_signature?(timestamp: '1765260000', body: '{"event":"message"}', signature: signature)).to be(false)
      end
    end

    it 'rejects a timestamp older than five minutes' do
      travel_to Time.zone.at(1_765_260_000 + 301) do
        expect(described_class.valid_signature?(timestamp: '1765260000', body: '{"event":"session"}', signature: signature)).to be(false)
      end
    end

    it 'rejects everything when no secret is configured' do
      with_modified_env(WHATSAPP_WEB_GATEWAY_SECRET: nil) do
        travel_to Time.zone.at(1_765_260_000) do
          expect(described_class.valid_signature?(timestamp: '1765260000', body: '{"event":"session"}', signature: signature)).to be(false)
        end
      end
    end
  end

  describe '#connect' do
    it 'asks the gateway to pair the expected number' do
      request = stub_request(:post, 'http://wa-gateway:8090/sessions/abc/connect')
                .with(body: { expected_phone: '6285000000001' }, headers: { 'Authorization' => 'Bearer test-secret' })
                .to_return(status: 200, body: { id: 'abc', status: 'pairing' }.to_json, headers: { 'Content-Type' => 'application/json' })

      expect(described_class.new('abc').connect(expected_phone: '6285000000001')).to include('status' => 'pairing')
      expect(request).to have_been_requested
    end
  end

  describe '#send_file' do
    let(:image) { Rails.root.join('spec/assets/avatar.png') }

    # Parsed back with Rack's strict multipart parser: a body the gateway (Go's ParseMultipartForm) would refuse
    # does not come out field by field.
    it 'sends the recipient, the caption and the file as a well-formed multipart body' do
      sent = nil
      stub_request(:post, 'http://wa-gateway:8090/sessions/abc/messages')
        .with { |request| sent = request }
        .to_return(status: 200, body: { id: '3EB0SENT' }.to_json, headers: { 'Content-Type' => 'application/json' })

      id = File.open(image, 'rb') do |io|
        described_class.new('abc').send_file(to: '6281234567890', io: io, filename: 'bukti.png', content_type: 'image/png', caption: 'Bukti transfer')
      end

      env = Rack::MockRequest.env_for('/', :method => 'POST', :input => sent.body, 'CONTENT_TYPE' => sent.headers['Content-Type'])
      form = Rack::Request.new(env).POST
      expect(id).to eq('3EB0SENT')
      expect(form).to include('to' => '6281234567890', 'caption' => 'Bukti transfer')
      expect(form['file']).to include(filename: 'bukti.png', type: 'image/png')
      expect(form['file'][:tempfile].read).to eq(File.binread(image))
    end
  end

  describe '#status' do
    it 'raises a gateway_unavailable error when the gateway drops the connection mid-request' do
      stub_request(:get, 'http://wa-gateway:8090/sessions/abc').to_raise(EOFError)

      expect { described_class.new('abc').status }
        .to raise_error(described_class::Error) { |error| expect(error.code).to eq('gateway_unavailable') }
    end

    it 'raises a gateway_unavailable error when the gateway does not answer' do
      stub_request(:get, 'http://wa-gateway:8090/sessions/abc').to_timeout

      expect { described_class.new('abc').status }
        .to raise_error(described_class::Error) { |error| expect(error.code).to eq('gateway_unavailable') }
    end
  end
end
