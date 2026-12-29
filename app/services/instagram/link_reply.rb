# Shapes a reply for Instagram: links become buttons, and long text is cut to Instagram's limits.
# https://developers.facebook.com/docs/messenger-platform/instagram/features/button-template
class Instagram::LinkReply
  MAX_TEXT_BYTES = 1000
  MAX_BUTTON_TEXT = 640
  MAX_BUTTONS = 3
  MAX_TITLE = 20
  URL = %r{https?://[^\s<>"“”«»]+}i
  EMPHASIZED_URL = %r{([*_])(https?://[^\s<>"“”«»]+?)\1(?=[\s.,;:!?)]|\z)}i

  def initialize(content)
    # Emphasis around a link would otherwise end up in its address.
    @content = content.to_s.gsub(EMPHASIZED_URL, '\2')
  end

  def buttons
    @buttons ||= urls.each_with_index.map do |url, index|
      { type: 'web_url', url: url, title: titles.uniq.size == titles.size ? titles[index] : "#{index + 1}. #{titles[index]}".first(MAX_TITLE) }
    end
  end

  # The text to send, in order. Buttons belong to the last one.
  def texts
    @texts ||= buttons.any? ? split(text_without_links, MAX_BUTTON_TEXT) : split(@content)
  end

  # Replaces the last text when Instagram does not accept the buttons.
  def texts_with_links
    split([texts.last, *(urls - texts.last.scan(URL).map { |url| clean(url) })].join("\n"))
  end

  private

  def urls
    @urls ||= @content.scan(URL).map { |url| clean(url) }.uniq.first(MAX_BUTTONS)
  end

  def clean(url)
    loop do
      last = url[-1]
      closes_text = '.,;:!?\'’…]}'.include?(last) || (last == ')' && url.count(')') > url.count('('))
      return url unless closes_text

      url = url.chop
    end
  end

  def titles
    @titles ||= urls.map do |url|
      address = url.sub(%r{\Ahttps?://(www\.)?}i, '').chomp('/')
      (address.length > MAX_TITLE ? address[%r{\A[^/?#]+}] : address).first(MAX_TITLE)
    end
  end

  # A link on its own line or closing the reply is dropped, since the button replaces it.
  # A link inside a sentence stays, or the sentence would lose its meaning.
  def text_without_links
    text = urls.reduce(@content) do |content, url|
      content.gsub(/^[ \t]*(?:[-•]|\d+\.)?[ \t]*#{Regexp.escape(url)}[ \t]*$\n?/, '')
             .sub(/(?<=\s)#{Regexp.escape(url)}[.!]?\s*\z/, '')
    end
    text.strip.presence || urls.first
  end

  def split(text, max_characters = MAX_TEXT_BYTES)
    parts = []
    rest = text.strip
    while rest.length > max_characters || rest.bytesize > MAX_TEXT_BYTES
      head = rest.first(max_characters).byteslice(0, MAX_TEXT_BYTES).scrub('')
      line_end = head.rindex("\n")
      cut = line_end && line_end > head.length / 2 ? line_end : head.rindex(/\s/)
      head = head.first(cut) if cut
      parts << head.strip
      rest = rest[head.length..].strip
    end
    parts << rest
  end
end
