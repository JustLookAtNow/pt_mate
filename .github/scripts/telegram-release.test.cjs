const test = require('node:test');
const assert = require('node:assert/strict');
const { sendRelease } = require('./telegram-release.cjs');

const env = {
  TG_CHAT_ID: 'test',
  VERSION: 'v3.0.0',
  REPO: 'JustLookAtNow/pt_mate',
  COMMIT_MSG: '## 新版设计\n\n---\n\n晴空、蓝天、月夜',
  TG_RELEASE_ASSET_LINES: '- Android APK',
};
const success = { ok: true, result: { message_id: 42 } };
const parseError = {
  ok: false, error_code: 400,
  description: "Bad Request: can't parse entities: Character '-' is reserved and must be escaped",
};

function simulate(...responses) {
  const messages = [];
  async function send(endpoint, payload) {
    assert.equal(endpoint, 'sendMessage');
    messages.push(payload);
    return responses.shift() || success;
  }
  return { send, messages };
}

test('horizontal rule is safe in MarkdownV2 without changing list items', async () => {
  const { send, messages } = simulate();
  await sendRelease(env, send, text => text);
  assert.equal(messages.length, 1);
  assert.equal(messages[0].parse_mode, 'MarkdownV2');
  assert.match(messages[0].text, /━━━━━━/);
  assert.match(messages[0].text, /- Android APK/);
});

test('Telegram parse error immediately switches to original text with a direct link', async () => {
  const { send, messages } = simulate(parseError);
  const response = await sendRelease(env, send, () => 'escaped markdown');
  assert.equal(response.result.message_id, 42);
  assert.equal(messages.length, 2);
  assert.equal(messages[0].parse_mode, 'MarkdownV2');
  assert.equal('parse_mode' in messages[1], false);
  assert.ok(messages[1].text.includes(env.COMMIT_MSG));
  assert.ok(messages[1].text.includes(env.TG_RELEASE_ASSET_LINES));
  assert.ok(messages[1].text.endsWith('https://github.com/JustLookAtNow/pt_mate/releases/tag/v3.0.0'));
});

test('formatter exception sends only plain text', async () => {
  const { send, messages } = simulate();
  await sendRelease(env, send, () => { throw new Error('invalid Markdown'); });
  assert.equal(messages.length, 1);
  assert.equal('parse_mode' in messages[0], false);
});

test('unrelated API failures retain the formatted payload on retry', async () => {
  const { send, messages } = simulate({ ok: false, error_code: 400, description: 'chat not found' });
  await sendRelease(env, send, text => text);
  assert.equal(messages.length, 2);
  assert.equal(messages[1].parse_mode, 'MarkdownV2');
});
