# Transcribes an audio blob with the audio_transcription model (one Captain response credit per transcript).
class Llm::SpeechToTextService < Llm::BaseAiService
  BYTE_LIMIT = 25.megabytes

  def self.available_for?(account)
    return false unless account.feature_enabled?('captain_integration')
    return false unless account.audio_transcriptions.present? || account.captain_audio_transcription_enabled?

    account.usage_limits.dig(:captain, :responses, :current_available).to_i.positive?
  end

  def self.too_large?(blob)
    blob.present? && blob.byte_size > BYTE_LIMIT
  end

  def initialize(blob:, account:)
    super(feature: 'audio_transcription', account: account)
    @blob = blob
    @account = account
    @model = Llm::FeatureRouter.resolve(feature: 'audio_transcription', account: account)[:model]
  end

  def perform
    audio_path = fetch_audio_file
    response = File.open(audio_path, 'rb') do |file|
      client.audio.transcribe(parameters: { model: model, file: file, temperature: 0.0 })
    end
    text = response['text'].to_s.strip
    @account.increment_response_usage if text.present?
    text
  ensure
    FileUtils.rm_f(audio_path) if audio_path
  end

  private

  # The API infers the format from the file extension, so keep (or derive) one.
  def fetch_audio_file
    extension = File.extname(@blob.filename.to_s).presence || ".#{@blob.content_type.to_s.split('/').last}"
    path = Rails.root.join('tmp', "speech-to-text-#{SecureRandom.hex(8)}#{extension}").to_s
    File.binwrite(path, @blob.download)
    path
  end
end
