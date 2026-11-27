# Transcribes an audio attachment once and keeps the text on the attachment (meta.transcribed_text), where
# the dashboard shows it and Captain reads it.
class Messages::AudioTranscriptionService
  pattr_initialize :attachment

  def perform
    return { error: 'Transcription limit exceeded' } unless Llm::SpeechToTextService.available_for?(account)

    existing = attachment.meta.to_h['transcribed_text']
    return { success: true, transcriptions: existing } if existing.present?
    return { error: 'Audio too large for transcription' } if Llm::SpeechToTextService.too_large?(attachment.file.blob)

    transcriptions = transcribe_audio
    return { error: 'Transcription returned no text' } if transcriptions.blank?

    attachment.update!(meta: attachment.meta.to_h.merge('transcribed_text' => transcriptions))
    # refresh open dashboards (an attachment without a stored file has nothing to render)
    attachment.message&.send_update_event if attachment.file.attached?
    { success: true, transcriptions: transcriptions }
  end

  private

  def account
    attachment.account
  end

  def transcribe_audio
    Llm::SpeechToTextService.new(blob: attachment.file.blob, account: account).perform
  end
end
