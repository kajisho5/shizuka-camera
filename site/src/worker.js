// Sotto のページ（site/public）を配る。古い住所（shizuka-camera.seventh-well.com）に来た人は、
// 同じパスのまま新しい住所（sotto.seventh-well.com）へ 301 で送る。中身は静的なページだけ。
const OLD_HOST = "shizuka-camera.seventh-well.com";
const NEW_HOST = "sotto.seventh-well.com";

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.hostname === OLD_HOST) {
      url.hostname = NEW_HOST;
      return Response.redirect(url.toString(), 301);
    }
    // Pro のページはいったん無くした（2026-12-17）。古いリンクから来た人は最初のページへ送る（戻すかもしれないので 302）
    const path = url.pathname.replace(/\/$/, "");
    if (path === "/pro" || path === "/pro.html") return Response.redirect(new URL("/", url).toString(), 302);
    if (path === "/en/pro" || path === "/en/pro.html") return Response.redirect(new URL("/en/", url).toString(), 302);
    return env.ASSETS.fetch(request);
  },
};
