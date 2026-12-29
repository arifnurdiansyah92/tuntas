require 'base64'

# With unified login the Send API returns `new_ig_dm_item` ids while webhooks carry `ig_dm_item`
# ids for the same message. Both decode to the same account, thread and message identity, so an
# id can be looked up in either form. Unknown formats are left alone.
# Ported from https://github.com/chatwoot/chatwoot/pull/16647
class Instagram::MessageId
  FORMAT = /\A(new_ig_dm_item|ig_dm_item):1:IGMessageID:\d+:\d+:\d+\z/
  ESCAPES = { 'A' => 'Z', 'B' => '/', 'C' => '+', 'D' => '=' }.freeze
  ENCODINGS = ESCAPES.invert.freeze
  SENT_TTL = 1.day.to_i

  class << self
    def aliases(source_id)
      decoded = Base64.strict_decode64(source_id.gsub(/Z([ABCD])/) { ESCAPES.fetch(Regexp.last_match(1)) })
      match = FORMAT.match(decoded)
      return [source_id] unless match && encode(decoded) == source_id

      prefix = match[1] == 'new_ig_dm_item' ? 'ig_dm_item' : 'new_ig_dm_item'
      [source_id, encode(decoded.sub(match[1], prefix))]
    rescue ArgumentError
      [source_id]
    end

    # One Tuntas message can go out as several Instagram messages, but it stores only the last id.
    # Remember every id we sent, so none of their echoes is taken for a reply typed in the app.
    def remember_sent(source_id)
      aliases(source_id).each { |id| Redis::Alfred.setex(sent_key(id), 1, SENT_TTL) }
    end

    def sent?(source_id)
      Redis::Alfred.exists?(sent_key(source_id))
    end

    private

    def sent_key(source_id)
      format(Redis::Alfred::IG_SENT_MESSAGE, source_id: source_id)
    end

    def encode(value)
      Base64.strict_encode64(value).gsub(%r{[Z/+=]}) { |character| "Z#{ENCODINGS.fetch(character)}" }
    end
  end
end
