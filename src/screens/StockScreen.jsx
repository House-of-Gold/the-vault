import { useState } from "react";
import { Link } from "react-router";
import Screen from "../components/Screen";
import SearchBar from "../components/SearchBar";
import ItemCard from "../components/ItemCard";
import useItems from "../hooks/useItems";
import { buttonVariants } from "../styles/themes";

const StockScreen = ({ role }) => {
  const { items, isLoading, error, refetch } = useItems();
  const [filter, setFilter] = useState("");

  const inStock = items.filter((item) => item.status === "in_stock");

  const filtered = inStock.filter((item) => {
    const search = filter.toLowerCase();
    return (
      item.name.toLowerCase().includes(search) ||
      item.code.toLowerCase().includes(search)
    );
  });

  //Order Items on the list by the last acquired, newest created_at first on ties
  const sorted = [...filtered].sort((a, b) => {
    const acquiredDiff = new Date(b.acquired_at) - new Date(a.acquired_at);
    if (acquiredDiff !== 0) return acquiredDiff;
    return new Date(b.created_at) - new Date(a.created_at);
  });

  return (
    <Screen title="Stock">
      <div className="mb-6">
        <SearchBar onSearch={setFilter} />
      </div>

      {isLoading ? <p className="text-text/55 text-sm">Loading...</p> : null}

      {error ? (
        <div className="flex items-center gap-3">
          <p className="text-accent-700 text-sm">{error.message}</p>
          <button onClick={refetch} className={buttonVariants.primary}>
            Retry
          </button>
        </div>
      ) : null}

      {!isLoading && !error ? (
        <div>
          <div className="flex items-center justify-between gap-3 mb-4">
            <p className="text-text/55 text-sm">
              {sorted.length} items in stock
            </p>
            {role === "admin" ? (
              <Link to="/add" className={buttonVariants.primary}>
                Add Item
              </Link>
            ) : null}
          </div>

          {sorted.length === 0 ? (
            <div className="text-center py-20">
              {inStock.length === 0 ? (
                <>
                  <p className="font-heading font-extrabold text-xl">
                    No items in stock
                  </p>
                  <p className="text-text/55 text-sm mt-1.5">
                    Admin can add a new item.
                  </p>
                </>
              ) : (
                <>
                  <p className="font-heading font-extrabold text-xl">
                    No items match
                  </p>
                  <p className="text-text/55 text-sm mt-1.5">
                    Try a different search.
                  </p>
                </>
              )}
            </div>
          ) : (
            <div className="grid grid-cols-2 sm:grid-cols-[repeat(auto-fill,216px)] justify-start gap-0">
              {sorted.map((item) => (
                <ItemCard key={item.id} item={item} />
              ))}
            </div>
          )}
        </div>
      ) : null}
    </Screen>
  );
};

export default StockScreen;
