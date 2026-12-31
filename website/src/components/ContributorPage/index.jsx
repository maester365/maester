import React from "react";
import Layout from "@site/src/react/shims/Layout.jsx";
import Link from "@site/src/react/shims/Link.jsx";
import { useDocsData } from "@site/src/react/shims/docsClient.js";
import contributorData from "@site/src/data/contributors.json";
import { MvpBadge, ProductIcons, SocialLinks, restoreRoleLabel } from "@site/src/react/ContributorsPage.jsx";
import { backupProduct } from "@site/src/lib/backup-products.mjs";
import styles from "./styles.module.css";

function TestList({ title, testIds }) {
  // contributors.json can list a test before its generated page is committed (a build without PowerShell uses
  // the committed pages), so link only to pages this build has.
  const docPaths = new Set(useDocsData(undefined).versions.flatMap((version) => version.docs.map((doc) => doc.path)));
  if (testIds.length === 0) return null;
  return (
    <section className={styles.section}>
      <h2>{title}</h2>
      <ul className={styles.testList}>
        {testIds.map((id) => {
          const path = contributorData.tests?.[id]?.path ?? `/docs/tests/${id}`;
          const content = (
            <>
              <span className={styles.testId}>{id}</span>
              <span className={styles.testTitle}>{contributorData.tests?.[id]?.title ?? ""}</span>
            </>
          );
          return (
            <li key={id}>
              {docPaths.has(path) ? <Link to={path}>{content}</Link> : <span className={styles.testRow}>{content}</span>}
            </li>
          );
        })}
      </ul>
    </section>
  );
}

const restoreRowLink = (type) => `/docs/backup/restore-coverage#restore-${type.replace(/[^a-z0-9]+/gi, "-").toLowerCase()}`;

function formatDay(day) {
  return new Date(`${day}T00:00:00Z`).toLocaleDateString("en-GB", { day: "numeric", month: "short", year: "numeric", timeZone: "UTC" });
}

// One row per recipe, with every role the person had on it: "Recipe author · Restore tester (30 Dec 2026)".
function RestoreWork({ profile }) {
  if (!profile.restoreWork?.length) return null;
  const byProduct = new Map();
  for (const work of profile.restoreWork) {
    if (!byProduct.has(work.product)) byProduct.set(work.product, new Map());
    const recipes = byProduct.get(work.product);
    if (!recipes.has(work.type)) recipes.set(work.type, { type: work.type, name: work.name, roles: [] });
    recipes.get(work.type).roles.push(work);
  }
  return (
    <section className={styles.section} id="backup-and-restore">
      <h2>Backup and restore</h2>
      <p className={styles.sectionNote}>
        Restore recipes let Maester put a setting back with no AI. These are the ones {profile.name} wrote, tested live
        in their own tenant, or fixed. <Link to="/docs/backup/restore-coverage">See every type</Link>.
      </p>
      {[...byProduct.entries()].map(([productKey, recipes]) => {
        const product = backupProduct(productKey);
        return (
          <div key={productKey} className={styles.restoreProduct}>
            <h3>
              {product.icon ? <img src={product.icon} alt="" width="18" height="18" loading="lazy" /> : <span className={styles.productInitials}>{product.initials}</span>}
              {product.name}
              <span className={styles.restoreCount}>{recipes.size} {recipes.size === 1 ? "recipe" : "recipes"}</span>
            </h3>
            <ul className={styles.testList}>
              {[...recipes.values()].map((recipe) => (
                <li key={recipe.type}>
                  <Link to={restoreRowLink(recipe.type)}>
                    <span className={styles.testTitle}>{recipe.name}</span>
                    <span className={styles.restoreRoles}>
                      {recipe.roles.map((work, index) => (
                        <span key={`${work.role}-${index}`} className={`${styles.roleBadge} ${styles[`role_${work.role}`] ?? ""}`}>
                          {restoreRoleLabel(work.role)}
                          {work.date ? ` · ${formatDay(work.date)}` : ""}
                          {work.issue ? ` · #${work.issue}` : ""}
                        </span>
                      ))}
                    </span>
                  </Link>
                </li>
              ))}
            </ul>
          </div>
        );
      })}
    </section>
  );
}

export default function ContributorPage({ contributorId }) {
  const profile = contributorData.profiles.find((candidate) => candidate.id === contributorId);
  if (!profile) {
    return (
      <Layout title="Contributor">
        <div className={styles.page}>
          <p>
            Contributor not found. <Link to="/contributors">Back to all contributors</Link>
          </p>
        </div>
      </Layout>
    );
  }

  const profileHref = profile.github ? `https://github.com/${profile.github}` : profile.url;
  return (
    <Layout
      title={`${profile.name} - Maester Contributor`}
      description={`Maester tests and restore recipes ${profile.name} wrote, tested and improved.`}
    >
      <div className={styles.page}>
        <header className={styles.header}>
          {profile.avatar ? (
            <img className={styles.avatar} src={profile.avatar} alt={profile.name} />
          ) : (
            <div className={`${styles.avatar} ${styles.avatarFallback}`}>{profile.initials}</div>
          )}
          <div>
            <h1>
              {profileHref ? <a href={profileHref} target="_blank" rel="noopener noreferrer">{profile.name}</a> : profile.name}
              {profile.mvp && <MvpBadge profile={profile} className={styles.mvpBadge} />}
            </h1>
            {profile.title && <p className={styles.headline}>{profile.title}</p>}
            {(profile.company || profile.location) && (
              <p className={styles.place}>
                {profile.company && <span>🏢 {profile.company}</span>}
                {profile.location && <span>{profile.locationFlag || "📍"} {profile.location}</span>}
              </p>
            )}
            <p className={styles.meta}>
              {profile.testsAuthored.length > 0 && (
                <span>✍️ {profile.testsAuthored.length} {profile.testsAuthored.length === 1 ? "test" : "tests"} authored</span>
              )}
              {profile.restoreWork?.length > 0 && (
                <a href="#backup-and-restore">
                  🛟 {new Set(profile.restoreWork.map((work) => work.type)).size} restore{" "}
                  {new Set(profile.restoreWork.map((work) => work.type)).size === 1 ? "recipe" : "recipes"}{" "}
                  <ProductIcons products={profile.restoreProducts} className={styles.metaProducts} />
                </a>
              )}
              {profile.github && (
                <a href={`https://github.com/maester365/maester/commits?author=${profile.github}`} target="_blank" rel="noopener noreferrer">
                  🤝 {profile.testsContributed.length > 0 ? `${profile.testsContributed.length} ` : ""}improvements
                </a>
              )}
              <Link to="/contributors">All contributors →</Link>
            </p>
            <SocialLinks profile={profile} className={styles.socials} />
          </div>
        </header>
        <TestList title="Tests authored" testIds={profile.testsAuthored} />
        <TestList title="Also contributed to" testIds={profile.testsContributed} />
        <RestoreWork profile={profile} />
      </div>
    </Layout>
  );
}
