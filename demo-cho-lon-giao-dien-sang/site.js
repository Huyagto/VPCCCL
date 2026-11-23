const menu = document.querySelector(".menu");
const navigation = document.querySelector("#nav");
function toggleMenu(isOpen) {
  navigation.classList.toggle("open", isOpen);
  menu.setAttribute("aria-expanded", String(isOpen));
}
menu.addEventListener("click", () => toggleMenu(menu.getAttribute("aria-expanded") === "false"));
navigation.addEventListener("click", event => { if (event.target.closest("a")) toggleMenu(false); });
document.addEventListener("keydown", event => {
  if (event.key === "Escape" && menu.getAttribute("aria-expanded") === "true") {
    toggleMenu(false);
    menu.focus();
  }
});
function bindFilters(selector, attribute, onChange) {
  const buttons = [...document.querySelectorAll(selector + " button")];
  buttons.forEach(button => button.addEventListener("click", () => {
    buttons.forEach(item => item.setAttribute("aria-pressed", String(item === button)));
    onChange(button.dataset[attribute]);
  }));
}
const input = document.querySelector("#query");
const services = [...document.querySelectorAll("[data-service]")];
let currentGroup = "all";
function normalize(text) {
  return text.toLowerCase().normalize("NFD").replace(/\p{M}/gu, "").replace(/đ/g, "d");
}
function renderServices() {
  const query = normalize(input.value.trim());
  for (const service of services) {
    const inGroup = currentGroup === "all" || service.dataset.service === currentGroup;
    service.hidden = !inGroup || !normalize(service.textContent).includes(query);
  }
  document.querySelector("#empty").hidden = services.some(service => !service.hidden);
}
bindFilters("#service-tabs", "filter", value => { currentGroup = value; renderServices(); });
input?.addEventListener("input", renderServices);
const articleList = document.querySelector("#posts");
const faq = document.querySelector("#faq");
function title(post) {
  const decoder = document.createElement("textarea");
  decoder.innerHTML = post.title.rendered;
  const text = decoder.value;
  return text === text.toLocaleUpperCase("vi") ? text.charAt(0) + text.slice(1).toLocaleLowerCase("vi") : text;
}
function makeLink(text, href) {
  const link = document.createElement("a");
  link.textContent = text;
  link.href = href;
  return link;
}
function renderPosts(category) {
  const items = posts.filter(post => post.categories.includes(Number(category))).map(post => {
    const item = document.createElement("li");
    const date = document.createElement("time");
    date.dateTime = post.date.slice(0, 10);
    date.textContent = date.dateTime.split("-").reverse().join("/");
    item.append(makeLink(title(post), post.link), date);
    return item;
  });
  articleList?.replaceChildren(...items);
}
bindFilters("#news-tabs", "category", renderPosts);
if (articleList) renderPosts(Number(articleList.dataset.start || 1));
for (const post of posts.filter(post => post.categories.includes(8))) {
  const question = document.createElement("details");
  const summary = document.createElement("summary");
  summary.textContent = title(post);
  question.append(summary, makeLink("Đọc hướng dẫn trên website", post.link));
  faq?.append(question);
}


if (input) {
  const group = new URLSearchParams(window.location.search).get("nhom");
  for (const button of document.querySelectorAll("#service-tabs [data-filter]")) {
    if (button.dataset.filter === group) button.click();
  }
}

if (input) {
  const query = new URLSearchParams(window.location.search).get("q");
  if (query) {
    input.value = query;
    renderServices();
  }
}
