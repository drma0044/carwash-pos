import { createApp } from './app.js';

let app;
/** نسخة واحدة لكل عملية تشغيل حتى يُعاد استخدام رمز الوصول لـ Google. */
const getApp = (env) => (app ??= createApp(env));

export default {
  fetch: (request, env, ctx) => getApp(env).fetch(request, ctx),
  scheduled: (_event, env, ctx) => ctx.waitUntil(getApp(env).scheduled()),
};
