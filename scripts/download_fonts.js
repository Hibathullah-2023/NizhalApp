const fs = require('fs');
const path = require('path');
const https = require('https');

const fontsDir = path.join(__dirname, '..', 'assets', 'fonts');

// Ensure directory exists
if (!fs.existsSync(fontsDir)) {
  fs.mkdirSync(fontsDir, { recursive: true });
}

const fonts = [
  {
    name: 'NotoSans-Regular.ttf',
    url: 'https://github.com/googlefonts/noto-fonts/raw/master/hinted/ttf/NotoSans/NotoSans-Regular.ttf'
  },
  {
    name: 'NotoSans-Bold.ttf',
    url: 'https://github.com/googlefonts/noto-fonts/raw/master/hinted/ttf/NotoSans/NotoSans-Bold.ttf'
  },
  {
    name: 'NotoSansMalayalam-Regular.ttf',
    url: 'https://github.com/googlefonts/noto-fonts/raw/master/hinted/ttf/NotoSansMalayalam/NotoSansMalayalam-Regular.ttf'
  },
  {
    name: 'NotoSansMalayalam-Bold.ttf',
    url: 'https://github.com/googlefonts/noto-fonts/raw/master/hinted/ttf/NotoSansMalayalam/NotoSansMalayalam-Bold.ttf'
  }
];

function download(url, dest) {
  return new Promise((resolve, reject) => {
    function get(url) {
      https.get(url, (res) => {
        if (res.statusCode === 302 || res.statusCode === 301) {
          get(res.headers.location);
          return;
        }
        if (res.statusCode !== 200) {
          reject(new Error(`Failed to download: status ${res.statusCode}`));
          return;
        }
        const file = fs.createWriteStream(dest);
        res.pipe(file);
        file.on('finish', () => {
          file.close();
          resolve();
        });
      }).on('error', (err) => {
        reject(err);
      });
    }
    get(url);
  });
}

async function run() {
  for (const font of fonts) {
    const dest = path.join(fontsDir, font.name);
    console.log(`Downloading ${font.name}...`);
    try {
      await download(font.url, dest);
      console.log(`Successfully downloaded ${font.name}`);
    } catch (e) {
      console.error(`Error downloading ${font.name}: ${e.message}`);
    }
  }
}

run();
