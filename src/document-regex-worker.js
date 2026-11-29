import { regexMatches } from './document-regex.js';

self.onmessage = ({ data }) => {
  try {
    self.postMessage({ matches: regexMatches(data.runs, data.query, data.caseSensitive, data.wholeWord) });
  } catch (error) {
    self.postMessage({ error: error instanceof SyntaxError ? '无效的正则表达式' : error.message });
  }
};
