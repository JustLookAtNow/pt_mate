const https = require('https');

async function formatMarkdown(text) {
  const formatter = await import('telegramify-markdown');
  return (formatter.default || formatter)(text);
}

async function sendRelease(env, send = sendRequest, format = formatMarkdown) {
  const { TG_CHAT_ID: chat_id, VERSION, REPO, COMMIT_MSG, TG_RELEASE_ASSET_LINES } = env;
  const url = `https://github.com/${REPO}/releases/tag/${VERSION}`;
  const title = `🎉 PT Mate ${VERSION} 发布了！`;
  const assets = TG_RELEASE_ASSET_LINES && `📦 可下载安装包\n${TG_RELEASE_ASSET_LINES}\n请前往 GitHub Release 下载`;
  const body = [COMMIT_MSG, assets].filter(Boolean).join('\n\n');
  const plain = { chat_id, text: `${title}\n\n${body}\n\n📱 GitHub Release: ${url}` };
  let payload = plain;
  try {
    const text = await format(`# ${title}\n\n${body}\n\n📱 [GitHub Release](${url})`);
    // telegramify-markdown leaves Markdown horizontal rules unescaped.
    payload = { chat_id, text: text.replace(/^-{3,}[ \t]*$/gm, '━━━━━━'), parse_mode: 'MarkdownV2' };
  } catch {
    console.warn('Telegram Markdown conversion failed, sending plain text.');
  }

  return sendWithRetry(async () => {
    const response = await send('sendMessage', payload);
    if (payload.parse_mode && response.error_code === 400 &&
        /can't parse entities|can't find end of (?:the )?entity|must be escaped/i.test(response.description)) {
      console.warn('Telegram rejected Markdown, sending plain text.');
      payload = plain;
      return send('sendMessage', payload);
    }
    return response;
  });
}

const delay = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

function sendRequest(endpoint, data) {
  return new Promise((resolve, reject) => {
    const url = `https://api.telegram.org/bot${process.env.TG_BOT_TOKEN}/${endpoint}`;
    const req = https.request(
      url,
      {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        timeout: 15000,
      },
      (res) => {
        let body = '';
        res.on('data', (chunk) => (body += chunk));
        res.on('end', () => {
          try {
            resolve(JSON.parse(body));
          } catch (error) {
            reject(error);
          }
        });
      },
    );

    req.on('timeout', () => {
      req.destroy();
      reject(new Error('Request timed out after 15 seconds'));
    });
    req.on('error', reject);

    if (data) {
      req.write(JSON.stringify(data));
    }

    req.end();
  });
}

async function sendWithRetry(request, maxRetries = 3) {
  for (let index = 0; index < maxRetries; index += 1) {
    try {
      const response = await request();
      if (response.ok) {
        return response;
      }
      console.error(`Telegram API error (Attempt ${index + 1}):`, JSON.stringify(response));
    } catch (error) {
      console.error(`Network error (Attempt ${index + 1}):`, error.message);
    }

    if (index < maxRetries - 1) {
      const waitTime = 2000 * (index + 1);
      console.log(`Retrying in ${waitTime}ms...`);
      await delay(waitTime);
    }
  }

  throw new Error(`Failed after ${maxRetries} attempts`);
}

async function main() {
  try {
    console.log('Sending message...');
    const sendRes = await sendRelease(process.env);
    const messageId = sendRes.result.message_id;

    console.log('Message sent successfully with ID:', messageId);

    await sendWithRetry(() => sendRequest('unpinAllChatMessages', { chat_id: process.env.TG_CHAT_ID }));
    await sendWithRetry(() => sendRequest('pinChatMessage', {
      chat_id: process.env.TG_CHAT_ID,
      message_id: messageId,
      disable_notification: false,
    }));

    console.log('Message pinned successfully');
  } catch (error) {
    console.error('Final Error:', error.message);
    process.exit(1);
  }
}

if (require.main === module) main();
module.exports = { sendRelease };
