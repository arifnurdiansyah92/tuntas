require 'rails_helper'

describe Instagram::LinkReply do
  def reply(content)
    described_class.new(content)
  end

  it 'moves a closing link into a button named after its address' do
    result = reply("Harganya Rp 95.000, Gan.\n\nhttps://playfast.id/katalog")

    expect(result.texts).to eq(['Harganya Rp 95.000, Gan.'])
    expect(result.buttons).to eq([{ type: 'web_url', url: 'https://playfast.id/katalog', title: 'playfast.id/katalog' }])
    expect(result.texts_with_links).to eq(["Harganya Rp 95.000, Gan.\nhttps://playfast.id/katalog"])
  end

  it 'keeps a link inside a sentence readable and leaves its punctuation out of the button' do
    result = reply('Buka https://playfast.id/cloud, lalu login.')

    expect(result.texts).to eq(['Buka https://playfast.id/cloud, lalu login.'])
    expect(result.buttons.pluck(:url)).to eq(['https://playfast.id/cloud'])
    expect(result.texts_with_links).to eq(['Buka https://playfast.id/cloud, lalu login.'])
  end

  it 'opens exactly the address that was written' do
    {
      'Ikuti https://instagram.com/playfast_' => 'https://instagram.com/playfast_',
      'Lihat (https://id.wikipedia.org/wiki/Mercury_(planet)).' => 'https://id.wikipedia.org/wiki/Mercury_(planet)',
      'Cek “https://playfast.id/katalog”…' => 'https://playfast.id/katalog',
      'Cek *https://playfast.id/store*, ya' => 'https://playfast.id/store',
      'Cek https://playfast.id/store?q=a&b=c…' => 'https://playfast.id/store?q=a&b=c'
    }.each { |content, url| expect(reply(content).buttons.pluck(:url)).to eq([url]) }
  end

  it 'does not cut a long link in half' do
    url = "https://playfast.id/#{'a' * 420}"

    expect(reply("#{'x' * 280} #{url} lalu login").texts.join(' ')).to include(url)
  end

  it 'shortens long addresses to the domain and tells equal titles apart' do
    result = reply("Cek:\n- https://playfast.id/game/football-manager\n- https://playfast.id/game/black-myth-wukong")

    expect(result.texts).to eq(['Cek:'])
    expect(result.buttons.pluck(:title)).to eq(['1. playfast.id', '2. playfast.id'])
  end

  it 'leaves links beyond the third in the text' do
    links = (1..4).map { |number| "https://playfast.id/#{number}" }
    result = reply("Pilih:\n#{links.join("\n")}")

    expect(result.buttons.size).to eq(3)
    expect(result.texts).to eq(["Pilih:\nhttps://playfast.id/4"])
  end

  it 'still has text when the reply is only a link' do
    expect(reply('https://playfast.id').texts).to eq(['https://playfast.id'])
  end

  it 'cuts long text within the limits without losing words' do
    words = Array.new(400) { |number| "kata#{number}🙏" }
    parts = reply(words.join(' ')).texts

    expect(parts.map(&:bytesize)).to all(be <= 1000)
    expect(parts.join(' ').split).to eq(words)
    expect(reply("#{words.join(' ')} https://playfast.id").texts.map(&:length)).to all(be <= 640)
  end
end
